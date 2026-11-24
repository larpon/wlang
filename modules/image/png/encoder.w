// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import archive.zip
$import encoding.binary
$import hash.adler32
$import hash.crc
$import image
$import mem
$import os

c_ihdr_len :: 13 // body bytes of an IHDR chunk
c_zlib_cmf :: u8(0x78) // zlib header byte of deflate with a 32K window

@[params]
pub struct EncodeConfig {
	level     int = 6 // deflate level, 0 (store) .. 9 (smallest and slowest)
	allocator mem.Allocator
}

// encode encodes `im` to PNG file bytes with 8 bit RGBA pixels.
pub fn encode(im &image.Image, config EncodeConfig) ![]u8 {
	if im.width <= 0 || im.height <= 0 || im.pixels.len != im.width * im.height * 4 {
		return error('png: cannot encode an image of size ${im.width}x${im.height} with ${im.pixels.len} bytes'@error)
	}
	if config.level < 0 || config.level > 9 {
		return error('png: invalid compression level ${config.level}, expected 0 to 9'@error)
	}
	alloc :: __pick_allocator(config.allocator, context.@allocator)
	raw := filter_rows(im, alloc)
	defer {
		raw.free()
	}
	compressed := zip.deflate_bytes(raw, allocator: alloc, level: config.level)!
	defer {
		compressed.free()
	}
	idat_len :: 2 + compressed.len + 4
	out := []u8{len: 8 + (12 + c_ihdr_len) + (12 + idat_len) + 12, @allocator: alloc}
	for i in 0..8 {
		out[i] = c_signature[i]
	}
	pos := 8
	write_chunk_start(&out, pos, .ihdr, c_ihdr_len)
	binary.write_be_u32(&out, pos + 8, u32(im.width))
	binary.write_be_u32(&out, pos + 12, u32(im.height))
	out[pos + 16] = u8(8)
	out[pos + 17] = u8(ColorType.rgba)
	write_chunk_crc(&out, pos, c_ihdr_len)
	pos += 12 + c_ihdr_len
	write_chunk_start(&out, pos, .idat, idat_len)
	out[pos + 8] = c_zlib_cmf
	out[pos + 9] = zlib_flags(config.level)
	if compressed.len > 0 {
		mem.memcpy(&u8(out.data) + pos + 10, compressed.data, isize(compressed.len))
	}
	binary.write_be_u32(&out, pos + 10 + compressed.len, adler32.sum_bytes(raw))
	write_chunk_crc(&out, pos, idat_len)
	pos += 12 + idat_len
	write_chunk_start(&out, pos, .iend, 0)
	write_chunk_crc(&out, pos, 0)
	return out
}

// write_file writes `im` to PNG file `path` with 8 bit RGBA pixels.
pub fn write_file(path string, im &image.Image, config EncodeConfig) ! {
	alloc :: __pick_allocator(config.allocator, context.@allocator)
	data := encode(im, level: config.level, allocator: alloc)!
	defer {
		data.free()
	}
	os.write_bytes(path, data, alloc)!
}

// zlib_flags returns the zlib header byte after `c_zlib_cmf`, its level hint matches deflate level `level`.
fn zlib_flags(level int) u8 {
	if level <= 1 {
		return u8(0x01)
	}
	if level <= 5 {
		return u8(0x5E)
	}
	if level == 6 {
		return u8(0x9C)
	}
	return u8(0xDA)
}

fn write_chunk_start(out &[]u8, pos int, kind Chunk, body_len int) {
	binary.write_be_u32(out, pos, u32(body_len))
	binary.write_be_u32(out, pos + 4, u32(kind))
}

fn write_chunk_crc(out &[]u8, pos int, body_len int) {
	binary.write_be_u32(out, pos + 8 + body_len, crc.crc32(&u8(out.data) + pos + 4, body_len + 4))
}

// filter_rows filters the rows of `im`, each row is a filter type byte and the filtered pixels.
fn filter_rows(im &image.Image, a mem.Allocator) []u8 {
	row_bytes :: im.width * 4
	stride :: row_bytes + 1
	raw := []u8{len: stride * im.height, @allocator: a}
	candidates := []u8{len: 5 * row_bytes, @allocator: a}
	defer {
		candidates.free()
	}
	for y in 0..im.height {
		cur :: y * row_bytes
		// all 5 filters, keep the one with the smallest sum of filtered bytes as signed values
		best := 0
		best_cost := -1
		for filter in 0..5 {
			cost := 0
			for i in 0..row_bytes {
				left := 0
				up := 0
				upleft := 0
				if i >= 4 {
					left = int(im.pixels[cur + i - 4])
				}
				if y > 0 {
					up = int(im.pixels[cur + i - row_bytes])
					if i >= 4 {
						upleft = int(im.pixels[cur + i - row_bytes - 4])
					}
				}
				filtered :: (int(im.pixels[cur + i]) - predict(filter, left, up, upleft)) & 0xFF
				candidates[filter * row_bytes + i] = u8(filtered)
				cost += if filtered < 128 { filtered } else { 256 - filtered }
			}
			if best_cost < 0 || cost < best_cost {
				best = filter
				best_cost = cost
			}
		}
		raw[y * stride] = u8(best)
		mem.memcpy(&u8(raw.data) + y * stride + 1, &u8(candidates.data) + best * row_bytes, isize(row_bytes))
	}
	return raw
}
