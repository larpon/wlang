// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import archive.zip
$import encoding.binary
$import hash.adler32
$import hash.crc
$import image
$import io
$import mem
$import os

c_adam7_x0 :: [7]int{0, 4, 0, 2, 0, 1, 0} // first column of each Adam7 pass
c_adam7_y0 :: [7]int{0, 0, 4, 0, 2, 0, 1} // first row of each Adam7 pass
c_adam7_dx :: [7]int{8, 8, 4, 4, 2, 2, 1} // column step of each Adam7 pass
c_adam7_dy :: [7]int{8, 8, 8, 4, 4, 2, 2} // row step of each Adam7 pass

struct Header {
	width      int
	height     int
	bit_depth  int
	color_type ColorType
	interlaced bool
}

fn (h &Header) row_byte_count(pixel_count int) int {
	return (pixel_count * h.color_type.channel_count() * h.bit_depth + 7) / 8
}

fn (h &Header) pixel_byte_count() int {
	bytes :: h.color_type.channel_count() * h.bit_depth / 8
	if bytes < 1 {
		return 1
	}
	return bytes
}

fn (h &Header) check_format() ! {
	if h.width <= 0 || h.height <= 0 || h.width > image.c_max_side || h.height > image.c_max_side
		|| i64(h.width) * i64(h.height) > i64(image.c_max_pixels) {
		return error('png: unsupported image size ${h.width}x${h.height}'@error)
	}
	depth :: h.bit_depth
	is_valid :: match h.color_type {
		.gray { depth == 1 || depth == 2 || depth == 4 || depth == 8 || depth == 16 }
		.palette { depth == 1 || depth == 2 || depth == 4 || depth == 8 }
		else { depth == 8 || depth == 16 }
	}
	if !is_valid {
		return error('png: invalid bit depth ${depth} for color type ${u8(h.color_type)}'@error)
	}
}

struct Decoder {
	header           Header
	palette          []u8 // `palette_len` RGBA entries
	palette_len      int
	has_color_key    bool // pixels equal to `color_key` are transparent
	color_key        [3]int
	image_data_parts []int // offset and length of all IDAT chunk bodies
}

fn (d &Decoder) free() {
	d.palette.free()
	d.image_data_parts.free()
}

// decode decodes PNG file bytes `data` to an RGBA8 image.
// All PNG color types and bit depths are supported.
// NOTE: 16 bit samples are reduced to 8 bits.
// Samples are not converted by the color space chunks (`gAMA`, `cHRM`, `sRGB` and `iCCP`).
pub fn decode(data []u8, a mem.Allocator) !image.Image {
	alloc :: __pick_allocator(a, context.@allocator)
	if data.len < 8 {
		return error('png: missing PNG signature'@error)
	}
	for i in 0..8 {
		if data[i] != c_signature[i] {
			return error('png: missing PNG signature'@error)
		}
	}
	d := Decoder{
		palette:          []u8{len: 256 * 4, @allocator: alloc}
		image_data_parts: []int{@allocator: alloc}
	}
	defer {
		d.free()
	}
	d.read_chunks(data)!
	image_data := d.join_image_data(data, alloc)
	defer {
		image_data.free()
	}
	raw := inflate_zlib(image_data, d.raw_byte_count()!, alloc)!
	defer {
		raw.free()
	}
	out := image.make(d.header.width, d.header.height, alloc)!
	d.decode_passes(&raw, &out) or {
		out.free()
		return err
	}
	return out
}

// read_file reads PNG file `path` to an RGBA8 image.
pub fn read_file(path string, a mem.Allocator) !image.Image {
	alloc :: __pick_allocator(a, context.@allocator)
	data := os.read_bytes(path, alloc)!
	defer {
		data.free()
	}
	return decode(data, alloc)!
}

fn (d &Decoder) read_chunks(data []u8) ! {
	pos := 8
	has_header := false
	is_image_data_done := false
	for {
		if pos + 12 > data.len {
			return error('png: file ends before the IEND chunk'@error)
		}
		body_len :: binary.read_be_u32(data, pos)
		if body_len > u32(0x7FFFFFFF) || i64(pos) + 12 + i64(body_len) > i64(data.len) {
			return error('png: chunk at offset ${pos} is truncated'@error)
		}
		len :: int(body_len)
		kind :: binary.read_be_u32(data, pos + 4)
		body :: pos + 8
		is_critical :: data[pos + 4] & u8(0x20) == u8(0)
		has_valid_crc :: crc.crc32(&u8(data.data) + pos + 4, len + 4) == binary.read_be_u32(data, body + len)
		pos = body + len + 4
		if !has_valid_crc {
			if is_critical {
				return error('png: CRC mismatch in chunk 0x${kind.hex()}'@error)
			}
			continue
		}
		if !has_header && kind != u32(Chunk.ihdr) {
			return error('png: first chunk is not IHDR'@error)
		}
		if kind != u32(Chunk.idat) && d.image_data_parts.len > 0 {
			is_image_data_done = true
		}
		chunk := chunk_of(kind) or {
			if is_critical {
				return error('png: unknown critical chunk 0x${kind.hex()}'@error)
			}
			continue
		}
		if chunk == .ihdr {
			if has_header || len != 13 {
				return error('png: invalid IHDR chunk'@error)
			}
			d.read_header(data, body)!
			has_header = true
		} else if chunk == .plte {
			if d.image_data_parts.len > 0 {
				return error('png: PLTE chunk after IDAT chunk'@error)
			}
			d.read_palette(data, body, len)!
		} else if chunk == .trns {
			// tRNS is only valid between PLTE and IDAT
			if d.image_data_parts.len == 0 {
				if d.header.color_type == .palette {
					d.read_palette_alpha(data, body, len)
				} else {
					d.read_color_key(data, body, len)
				}
			}
		} else if chunk == .idat {
			if is_image_data_done {
				return error('png: IDAT chunks are not consecutive'@error)
			}
			d.image_data_parts << body
			d.image_data_parts << len
		} else if chunk == .iend {
			break
		}
	}
	if d.image_data_parts.len == 0 {
		return error('png: no IDAT chunk'@error)
	}
	if d.header.color_type == .palette && d.palette_len == 0 {
		return error('png: palette image without PLTE chunk'@error)
	}
}

fn (d &Decoder) read_header(data []u8, body int) ! {
	color_type :: color_type_of(data[body + 9]) or {
		return error('png: invalid color type ${data[body + 9]}'@error)
	}
	d.header = Header{
		width:      int(binary.read_be_u32(data, body))
		height:     int(binary.read_be_u32(data, body + 4))
		bit_depth:  int(data[body + 8])
		color_type: color_type
		interlaced: data[body + 12] == u8(1)
	}
	if data[body + 10] != u8(0) || data[body + 11] != u8(0) || data[body + 12] > u8(1) {
		return error('png: unknown compression, filter or interlace method'@error)
	}
	if binary.read_be_u32(data, body) > u32(0x7FFFFFFF) || binary.read_be_u32(data, body + 4) > u32(0x7FFFFFFF) {
		return error('png: unsupported image size'@error)
	}
	d.header.check_format()!
}

fn (d &Decoder) read_palette(data []u8, body int, len int) ! {
	if d.header.color_type == .gray || d.header.color_type == .gray_alpha {
		return error('png: PLTE chunk in a gray image'@error)
	}
	entries :: len / 3
	if len % 3 != 0 || entries < 1 || entries > 256 || d.palette_len > 0 {
		return error('png: invalid PLTE chunk'@error)
	}
	if d.header.color_type == .palette && entries > 1 << d.header.bit_depth {
		return error('png: PLTE chunk has ${entries} entries, more than bit depth ${d.header.bit_depth} allows'@error)
	}
	for i in 0..entries {
		d.palette[i * 4] = data[body + i * 3]
		d.palette[i * 4 + 1] = data[body + i * 3 + 1]
		d.palette[i * 4 + 2] = data[body + i * 3 + 2]
		d.palette[i * 4 + 3] = u8(255)
	}
	d.palette_len = entries
}

// read_palette_alpha reads the alpha of the first palette entries from a tRNS chunk, an invalid chunk is ignored.
fn (d &Decoder) read_palette_alpha(data []u8, body int, len int) {
	if len > d.palette_len {
		return
	}
	for i in 0..len {
		d.palette[i * 4 + 3] = data[body + i]
	}
}

// read_color_key reads the transparent gray or RGB value of a tRNS chunk, an invalid chunk is ignored.
fn (d &Decoder) read_color_key(data []u8, body int, len int) {
	color_type :: d.header.color_type
	if color_type == .gray && len == 2 {
		d.has_color_key = true
		d.color_key[0] = int(binary.read_be_u16(data, body))
	} else if color_type == .rgb && len == 6 {
		d.has_color_key = true
		for i in 0..3 {
			d.color_key[i] = int(binary.read_be_u16(data, body + i * 2))
		}
	}
}

fn (d &Decoder) join_image_data(data []u8, a mem.Allocator) []u8 {
	total := 0
	for i := 1; i < d.image_data_parts.len; i += 2 {
		total += d.image_data_parts[i]
	}
	joined := []u8{len: total, @allocator: a}
	at := 0
	for i := 0; i < d.image_data_parts.len; i += 2 {
		len :: d.image_data_parts[i + 1]
		if len > 0 {
			mem.memcpy(&u8(joined.data) + at, &u8(data.data) + d.image_data_parts[i], isize(len))
		}
		at += len
	}
	return joined
}

fn pass_size(full int, start int, step int) int {
	if full <= start {
		return 0
	}
	return (full - start + step - 1) / step
}

// raw_byte_count returns the size of the inflated image data, a filter type byte and the pixels of all rows.
fn (d &Decoder) raw_byte_count() !int {
	h :: d.header
	total := i64(0)
	if !h.interlaced {
		total = i64(h.height) * i64(1 + h.row_byte_count(h.width))
	} else {
		for p in 0..7 {
			width :: pass_size(h.width, c_adam7_x0[p], c_adam7_dx[p])
			height :: pass_size(h.height, c_adam7_y0[p], c_adam7_dy[p])
			if width > 0 && height > 0 {
				total += i64(height) * i64(1 + h.row_byte_count(width))
			}
		}
	}
	if total > i64(0x7FFFFFFF) {
		return error('png: unsupported image size ${h.width}x${h.height} with ${h.bit_depth} bit samples'@error)
	}
	return int(total)
}

struct RawSink {
	data        &u8
	cap         int
	len         int
	is_overflow bool // a write did not fit in `cap`
}

fn write_raw_sink(user_data &void, src &u8, n int) int {
	s :: &RawSink(user_data)
	if n > s.cap - s.len {
		s.is_overflow = true
		return -1
	}
	mem.memcpy(s.data + s.len, src, isize(n))
	s.len += n
	return n
}

// inflate_zlib inflates zlib stream `stream` to `expected` bytes, an error if it inflates to more or less bytes.
fn inflate_zlib(stream []u8, expected int, a mem.Allocator) ![]u8 {
	if stream.len < 6 {
		return error('png: image data is too short'@error)
	}
	cmf :: int(stream[0])
	flags :: int(stream[1])
	if cmf & 0x0F != 8 || cmf >> 4 > 7 || (cmf * 256 + flags) % 31 != 0 || flags & 0x20 != 0 {
		return error('png: invalid zlib header'@error)
	}
	raw := []u8{len: expected, @allocator: a}
	sink := RawSink{
		data: &u8(raw.data)
		cap:  expected
	}
	inflate_into(stream, &sink, a) or {
		raw.free()
		if sink.is_overflow {
			return error('png: image data has more than ${expected} bytes of image size'@error)
		}
		return error('png: ${err.msg()}'@error)
	}
	if sink.len != expected {
		raw.free()
		return error('png: image data has ${sink.len} bytes, expected ${expected}'@error)
	}
	if adler32.sum_bytes(raw) != binary.read_be_u32(stream, stream.len - 4) {
		raw.free()
		return error('png: Adler-32 mismatch in image data'@error)
	}
	return raw
}

fn inflate_into(stream []u8, sink &RawSink, a mem.Allocator) ! {
	src := io.new_reader_from_bytes(stream, a)!
	defer {
		src.free()
	}
	dst := io.new_writer_to_callbacks(user_data: sink, write_fn: write_raw_sink, allocator: a)!
	defer {
		dst.free()
	}
	zip.inflate_stream(src, u64(2), u64(stream.len - 6), dst, allocator: a)!
}

fn (d &Decoder) decode_passes(raw &[]u8, out &image.Image) ! {
	h :: d.header
	if !h.interlaced {
		d.decode_pass(raw, 0, h.width, h.height, 0, 0, 1, 1, out)!
		return
	}
	at := 0
	for p in 0..7 {
		width :: pass_size(h.width, c_adam7_x0[p], c_adam7_dx[p])
		height :: pass_size(h.height, c_adam7_y0[p], c_adam7_dy[p])
		if width > 0 && height > 0 {
			d.decode_pass(raw, at, width, height, c_adam7_x0[p], c_adam7_y0[p], c_adam7_dx[p], c_adam7_dy[p], out)!
			at += height * (1 + h.row_byte_count(width))
		}
	}
}

// unfilter_row unfilters filter type `filter` of the row at `cur`, `prev` is the previous row or `-1` for the first row.
fn unfilter_row(raw &[]u8, cur int, prev int, row_bytes int, bpp int, filter int) {
	if filter == 1 || (filter == 4 && prev < 0) {
		// Paeth predicts `left` if there is no previous row
		for i in bpp..row_bytes {
			raw[cur + i] = u8((int(raw[cur + i]) + int(raw[cur + i - bpp])) & 0xFF)
		}
	} else if filter == 2 {
		if prev >= 0 {
			for i in 0..row_bytes {
				raw[cur + i] = u8((int(raw[cur + i]) + int(raw[prev + i])) & 0xFF)
			}
		}
	} else if filter == 3 {
		for i in 0..row_bytes {
			left :: if i >= bpp { int(raw[cur + i - bpp]) } else { 0 }
			up :: if prev >= 0 { int(raw[prev + i]) } else { 0 }
			raw[cur + i] = u8((int(raw[cur + i]) + (left + up) / 2) & 0xFF)
		}
	} else if filter == 4 {
		// Paeth predicts `up` for the first pixel
		for i in 0..bpp {
			raw[cur + i] = u8((int(raw[cur + i]) + int(raw[prev + i])) & 0xFF)
		}
		for i in bpp..row_bytes {
			predicted :: paeth(int(raw[cur + i - bpp]), int(raw[prev + i]), int(raw[prev + i - bpp]))
			raw[cur + i] = u8((int(raw[cur + i]) + predicted) & 0xFF)
		}
	}
}

fn (d &Decoder) decode_pass(raw &[]u8, start int, width int, height int, x0 int, y0 int, dx int, dy int, out &image.Image) ! {
	row_bytes :: d.header.row_byte_count(width)
	stride :: row_bytes + 1
	bpp :: d.header.pixel_byte_count()
	for row in 0..height {
		line :: start + row * stride
		filter :: int(raw[line])
		if filter > 4 {
			return error('png: invalid filter type ${filter}'@error)
		}
		cur :: line + 1
		unfilter_row(raw, cur, if row > 0 { cur - stride } else { -1 }, row_bytes, bpp, filter)
		d.convert_row(raw, cur, width, out, y0 + row * dy, x0, dx)!
	}
}

fn sample_at(raw []u8, cur int, index int, bit_depth int) int {
	if bit_depth == 8 {
		return int(raw[cur + index])
	}
	if bit_depth == 16 {
		return (int(raw[cur + index * 2]) << 8) | int(raw[cur + index * 2 + 1])
	}
	bit :: index * bit_depth
	shift :: 8 - bit_depth - (bit & 7)
	return (int(raw[cur + (bit >> 3)]) >> shift) & ((1 << bit_depth) - 1)
}

fn sample_to_u8(sample int, bit_depth int) u8 {
	if bit_depth == 16 {
		return u8(sample >> 8)
	}
	return u8(sample * 255 / ((1 << bit_depth) - 1))
}

@[inline]
fn set_pixel(pixels &[]u8, at int, r u8, g u8, b u8, a u8) {
	pixels[at] = r
	pixels[at + 1] = g
	pixels[at + 2] = b
	pixels[at + 3] = a
}

// convert_row converts the `width` pixels of the row at `cur` to row `y` of `out`, from column `x0` in steps of `dx`.
fn (d &Decoder) convert_row(raw []u8, cur int, width int, out &image.Image, y int, x0 int, dx int) ! {
	depth :: d.header.bit_depth
	color_type :: d.header.color_type
	pixels :: out.pixels
	step :: dx * 4
	at := (y * out.width + x0) * 4
	if depth == 8 && color_type == .rgba {
		if dx == 1 {
			mem.memcpy(&u8(pixels.data) + at, &u8(raw.data) + cur, isize(width * 4))
			return
		}
		for i in 0..width {
			set_pixel(&pixels, at, raw[cur + i * 4], raw[cur + i * 4 + 1], raw[cur + i * 4 + 2], raw[cur + i * 4 + 3])
			at += step
		}
		return
	}
	if depth == 8 && color_type == .rgb {
		for i in 0..width {
			r :: raw[cur + i * 3]
			g :: raw[cur + i * 3 + 1]
			b :: raw[cur + i * 3 + 2]
			is_key :: d.has_color_key && int(r) == d.color_key[0] && int(g) == d.color_key[1] && int(b) == d.color_key[2]
			set_pixel(&pixels, at, r, g, b, if is_key { u8(0) } else { u8(255) })
			at += step
		}
		return
	}
	for i in 0..width {
		if color_type == .palette {
			index :: sample_at(raw, cur, i, depth)
			if index >= d.palette_len {
				return error('png: palette index ${index} out of range'@error)
			}
			set_pixel(&pixels, at, d.palette[index * 4], d.palette[index * 4 + 1], d.palette[index * 4 + 2], d.palette[index * 4 + 3])
		} else if color_type == .gray || color_type == .gray_alpha {
			channels :: if color_type == .gray { 1 } else { 2 }
			gray :: sample_at(raw, cur, i * channels, depth)
			value :: sample_to_u8(gray, depth)
			alpha := u8(255)
			if channels == 2 {
				alpha = sample_to_u8(sample_at(raw, cur, i * 2 + 1, depth), depth)
			} else if d.has_color_key && gray == d.color_key[0] {
				alpha = u8(0)
			}
			set_pixel(&pixels, at, value, value, value, alpha)
		} else {
			channels :: if color_type == .rgb { 3 } else { 4 }
			red :: sample_at(raw, cur, i * channels, depth)
			green :: sample_at(raw, cur, i * channels + 1, depth)
			blue :: sample_at(raw, cur, i * channels + 2, depth)
			alpha := u8(255)
			if channels == 4 {
				alpha = sample_to_u8(sample_at(raw, cur, i * 4 + 3, depth), depth)
			} else if d.has_color_key && red == d.color_key[0] && green == d.color_key[1] && blue == d.color_key[2] {
				alpha = u8(0)
			}
			set_pixel(&pixels, at, sample_to_u8(red, depth), sample_to_u8(green, depth), sample_to_u8(blue, depth), alpha)
		}
		at += step
	}
}
