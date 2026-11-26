// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import image
$import mem
$import os

c_max_blocks_in_mcu :: 10 // max blocks (or samples) of one MCU in an interleaved scan
c_lookup_bits :: 9 // width of the direct Huffman lookup index

// DecodeConfig configures `decode_with`.
@[params]
pub struct DecodeConfig {
	apply_orientation bool = true // rotate and flip the image by its EXIF orientation
	allocator         mem.Allocator
}

struct HuffTable {
	is_defined bool
	lookup     [512]u16 // `length << 8 | symbol` of codes up to `c_lookup_bits` bits, 0 for longer codes
	max_code   [18]int // largest code of each length, -1 if there is none
	val_offset [18]int // index in `values` of a code minus the code
	values     [256]u8
}

struct Component {
	id          int
	h           int // horizontal sampling factor
	v           int // vertical sampling factor
	quant_index int
	quant       Quant // dequantization values in natural order, copied at the first scan of the component
	has_quant   bool
	dc_table    int
	ac_table    int
	width       int // samples per row
	height      int // sample rows
	blocks_x    int // blocks per row of `coefs`, or samples per row of `samples`
	blocks_y    int
	coefs       []i16 // 64 coefficients in natural order of all blocks
	samples     []u16 // samples of a lossless frame
	dc_pred     int
	first_row   int // first sample row of the lossless restart interval
	first_col   int // first sample column of the lossless restart interval
	plane       []u8 // 8 bit samples, `stride` per row
	stride      int
	upsampling  Upsampling
}

enum ScanMode {
	huffman_sequential
	huffman_dc_first
	huffman_dc_refine
	huffman_ac_first
	huffman_ac_refine
	huffman_lossless
	arith_sequential
	arith_dc_first
	arith_dc_refine
	arith_ac_first
	arith_ac_refine
}

struct Decoder {
	data             []u8
	pos              int
	alloc            mem.Allocator
	// frame
	has_frame        bool
	width            int
	height           int
	precision        int
	process          Process
	is_arithmetic    bool
	comp_count       int
	comps            [4]Component
	max_h            int
	max_v            int
	mcus_x           int
	mcus_y           int
	block_size       int // 8, or 1 for lossless frames
	is_allocated     bool
	// tables
	quant            [4]Quant
	quant_defined    [4]bool
	dc_tables        [4]HuffTable
	ac_tables        [4]HuffTable
	arith_dc_low     [4]int
	arith_dc_high    [4]int
	arith_ac_k       [4]int
	restart_interval int
	// markers
	has_jfif         bool
	has_adobe        bool
	adobe_transform  int
	orientation      int
	// scan
	scan_comps       [4]int
	scan_count       int
	ss               int
	se               int
	ah               int
	al               int
	mode             ScanMode
	eobrun           int
	scans_done       int
	// entropy decoder input
	acc              u64
	nbits            int
	fake_bytes       int // zero bytes added after a marker or the end of data
	marker_hit       bool
	is_data_end      bool
	is_corrupt       bool
	arith            ArithState
}

fn new_decoder(data []u8, a mem.Allocator) &Decoder {
	d := &Decoder{
		data:        data
		alloc:       a
		orientation: 1
		@allocator:  a
	}
	for i in 0..4 {
		d.arith_dc_low[i] = 0
		d.arith_dc_high[i] = 1
		d.arith_ac_k[i] = 5
	}
	return d
}

fn (d &Decoder) free() {
	for i in 0..d.comp_count {
		d.comps[i].coefs.free()
		d.comps[i].samples.free()
		d.comps[i].plane.free()
	}
	d.alloc.free(d)
}

// decode decodes JPEG file bytes `data` to an RGBA8 image, rotated and flipped by its EXIF orientation.
// Baseline, extended (8 and 12 bit), progressive and lossless JPEG with Huffman or arithmetic coding are supported.
// NOTE: Samples of more than 8 bits are reduced to 8 bits. Embedded ICC color profiles are not applied.
pub fn decode(data []u8, a mem.Allocator) !image.Image {
	return decode_with(data, allocator: a)!
}

// decode_with decodes JPEG file bytes `data` to an RGBA8 image, see `decode`.
pub fn decode_with(data []u8, config DecodeConfig) !image.Image {
	alloc :: __pick_allocator(config.allocator, context.@allocator)
	d := new_decoder(data, alloc)
	defer {
		d.free()
	}
	d.read_markers(false)!
	if d.scans_done == 0 {
		return error('jpeg: no image data'@error)
	}
	out := image.make(d.width, d.height, alloc)!
	d.write_pixels(&out)
	if !config.apply_orientation || d.orientation == 1 {
		return out
	}
	return orient(&out, d.orientation, alloc)
}

// read_file reads JPEG file `path` to an RGBA8 image, see `decode`.
pub fn read_file(path string, a mem.Allocator) !image.Image {
	alloc :: __pick_allocator(a, context.@allocator)
	data := os.read_bytes(path, alloc)!
	defer {
		data.free()
	}
	return decode(data, alloc)!
}

// decode_info returns the size, format and EXIF orientation of JPEG file bytes `data`.
pub fn decode_info(data []u8, a mem.Allocator) !Info {
	d := new_decoder(data, __pick_allocator(a, context.@allocator))
	defer {
		d.free()
	}
	d.read_markers(true)!
	return Info{
		width:         d.width
		height:        d.height
		components:    d.comp_count
		precision:     d.precision
		process:       d.process
		is_arithmetic: d.is_arithmetic
		orientation:   d.orientation
	}
}

// orient returns `im` rotated and flipped by EXIF orientation `orientation`, `im` is freed if a copy is returned.
fn orient(im &image.Image, orientation int, a mem.Allocator) image.Image {
	if orientation == 2 {
		im.flip_horizontal()
		return *im
	}
	if orientation == 4 {
		im.flip_vertical()
		return *im
	}
	turns := match orientation {
		3 { 2 }
		8 { 3 }
		else { 1 }
	}
	out := im.copy_rotated_90(turns, a)
	im.free()
	if orientation == 5 {
		out.flip_horizontal()
	} else if orientation == 7 {
		out.flip_vertical()
	}
	return out
}

@[inline]
fn (d &Decoder) read_u16(at int) int {
	return (int(d.data[at]) << 8) | int(d.data[at + 1])
}

// next_marker returns the next marker code at or after `d.pos`, or -1 at the end of the data.
fn (d &Decoder) next_marker() int {
	for d.pos < d.data.len {
		if d.data[d.pos] != 0xFF {
			d.pos++
			continue
		}
		for d.pos < d.data.len && d.data[d.pos] == 0xFF {
			d.pos++
		}
		if d.pos >= d.data.len {
			break
		}
		code := int(d.data[d.pos])
		d.pos++
		if code != 0 {
			return code
		}
	}
	return -1
}

fn (d &Decoder) read_markers(is_info_only bool) ! {
	if d.data.len < 4 || d.data[0] != 0xFF || d.data[1] != c_marker_soi {
		return error('jpeg: missing SOI marker'@error)
	}
	d.pos = 2
	for {
		marker := d.next_marker()
		if marker < 0 || marker == c_marker_eoi {
			if !d.has_frame {
				return error('jpeg: no frame header'@error)
			}
			if is_info_only {
				return
			}
			if d.scans_done == 0 {
				return error('jpeg: file ends before the image data'@error)
			}
			return
		}
		if (marker >= c_marker_rst0 && marker < c_marker_rst0 + 8) || marker == 0x01 {
			continue
		}
		if d.pos + 2 > d.data.len {
			return error('jpeg: marker segment 0x${u8(marker).hex()} is truncated'@error)
		}
		len := d.read_u16(d.pos)
		if len < 2 || d.pos + len > d.data.len {
			return error('jpeg: marker segment 0x${u8(marker).hex()} is truncated'@error)
		}
		body := d.pos + 2
		end := d.pos + len
		d.pos = end
		match marker {
			c_marker_sof0, c_marker_sof1, c_marker_sof2, c_marker_sof3, c_marker_sof9, c_marker_sof10 {
				d.read_frame(marker, body, end)!
			}
			c_marker_sof11 {
				return error('jpeg: lossless arithmetic coding (SOF11) is not supported'@error)
			}
			0xC5, 0xC6, 0xC7, 0xCD, 0xCE, 0xCF {
				return error('jpeg: hierarchical JPEG (SOF${marker - 0xC0}) is not supported'@error)
			}
			c_marker_dht {
				d.read_huffman_tables(body, end)!
			}
			c_marker_dqt {
				d.read_quant_tables(body, end)!
			}
			c_marker_dac {
				d.read_arith_conditioning(body, end)!
			}
			c_marker_dri {
				if len != 4 {
					return error('jpeg: invalid DRI marker'@error)
				}
				d.restart_interval = d.read_u16(body)
			}
			c_marker_app0 {
				if end - body >= 5 && d.has_text(body, 'JFIF\0') {
					d.has_jfif = true
				}
			}
			c_marker_app1 {
				if end - body >= 6 && d.has_text(body, 'Exif\0\0') {
					d.orientation = read_exif_orientation(d.data, body + 6, end)
				}
			}
			c_marker_app14 {
				if end - body >= 12 && d.has_text(body, 'Adobe') {
					d.has_adobe = true
					d.adobe_transform = int(d.data[body + 11])
				}
			}
			c_marker_sos {
				if !d.has_frame {
					return error('jpeg: scan before frame header'@error)
				}
				if is_info_only {
					return
				}
				d.read_scan_header(body, end)!
				d.decode_scan()!
				d.scans_done++
			}
			else {
				// APPn, COM, DNL and reserved markers are skipped, a frame with height 0 is rejected
			}
		}
	}
}

fn (d &Decoder) has_text(at int, text string) bool {
	for i in 0..int(text.len) {
		if d.data[at + i] != text[i] {
			return false
		}
	}
	return true
}

// read_exif_orientation returns the orientation of the EXIF TIFF data between `start` and `end`, or 1.
fn read_exif_orientation(data []u8, start int, end int) int {
	if end - start < 8 {
		return 1
	}
	is_little := data[start] == `I` && data[start + 1] == `I`
	if !is_little && !(data[start] == `M` && data[start + 1] == `M`) {
		return 1
	}
	ifd := i64(exif_u32(data, start + 4, is_little))
	if ifd < 8 || i64(start) + ifd + 2 > i64(end) {
		return 1
	}
	at := start + int(ifd)
	count := exif_u16(data, at, is_little)
	for i in 0..count {
		entry := at + 2 + i * 12
		if entry + 12 > end {
			break
		}
		if exif_u16(data, entry, is_little) == 0x0112 && exif_u16(data, entry + 2, is_little) == 3 {
			value := exif_u16(data, entry + 8, is_little)
			return if value >= 1 && value <= 8 { value } else { 1 }
		}
	}
	return 1
}

fn exif_u16(data []u8, at int, is_little bool) int {
	if is_little {
		return int(data[at]) | (int(data[at + 1]) << 8)
	}
	return (int(data[at]) << 8) | int(data[at + 1])
}

fn exif_u32(data []u8, at int, is_little bool) u32 {
	low := u32(exif_u16(data, at + if is_little { 0 } else { 2 }, is_little))
	high := u32(exif_u16(data, at + if is_little { 2 } else { 0 }, is_little))
	return (high << 16) | low
}

fn (d &Decoder) read_frame(marker int, body int, end int) ! {
	if d.has_frame {
		return error('jpeg: more than one frame header'@error)
	}
	if end - body < 6 {
		return error('jpeg: invalid frame header'@error)
	}
	d.has_frame = true
	d.process = match marker {
		c_marker_sof0 { .baseline }
		c_marker_sof2, c_marker_sof10 { .progressive }
		c_marker_sof3 { .lossless }
		else { .extended }
	}
	d.is_arithmetic = marker == c_marker_sof9 || marker == c_marker_sof10
	d.precision = int(d.data[body])
	d.height = d.read_u16(body + 1)
	d.width = d.read_u16(body + 3)
	comp_count := int(d.data[body + 5])
	if d.process == .lossless {
		if d.precision < 2 || d.precision > 16 {
			return error('jpeg: invalid lossless sample precision ${d.precision}'@error)
		}
	} else if !(d.precision == 8 || (d.precision == 12 && d.process != .baseline)) {
		return error('jpeg: unsupported sample precision ${d.precision}'@error)
	}
	if d.height == 0 {
		return error('jpeg: frames with the height in a DNL marker are not supported'@error)
	}
	if d.width == 0 || i64(d.width) * i64(d.height) > i64(image.c_max_pixels) {
		return error('jpeg: unsupported image size ${d.width}x${d.height}'@error)
	}
	if comp_count != 1 && comp_count != 3 && comp_count != 4 {
		return error('jpeg: unsupported component count ${comp_count}'@error)
	}
	if end - body != 6 + comp_count * 3 {
		return error('jpeg: invalid frame header length'@error)
	}
	d.comp_count = comp_count
	d.max_h = 1
	d.max_v = 1
	for i in 0..d.comp_count {
		at := body + 6 + i * 3
		c := &d.comps[i]
		c.id = int(d.data[at])
		c.h = int(d.data[at + 1]) >> 4
		c.v = int(d.data[at + 1]) & 15
		c.quant_index = int(d.data[at + 2])
		if c.h < 1 || c.h > 4 || c.v < 1 || c.v > 4 {
			return error('jpeg: invalid sampling factors ${c.h}x${c.v}'@error)
		}
		if c.quant_index > 3 {
			return error('jpeg: invalid quantization table ${c.quant_index}'@error)
		}
		if c.h > d.max_h {
			d.max_h = c.h
		}
		if c.v > d.max_v {
			d.max_v = c.v
		}
	}
	d.block_size = if d.process == .lossless { 1 } else { 8 }
	d.mcus_x = div_ceil(d.width, d.max_h * d.block_size)
	d.mcus_y = div_ceil(d.height, d.max_v * d.block_size)
	for i in 0..d.comp_count {
		c := &d.comps[i]
		c.width = div_ceil(d.width * c.h, d.max_h)
		c.height = div_ceil(d.height * c.v, d.max_v)
		c.blocks_x = d.mcus_x * c.h
		c.blocks_y = d.mcus_y * c.v
		c.upsampling = upsampling_of(c, d.max_h, d.max_v)
	}
}

fn (d &Decoder) allocate_components() {
	d.is_allocated = true
	for i in 0..d.comp_count {
		c := &d.comps[i]
		count := c.blocks_x * c.blocks_y
		if d.process == .lossless {
			c.samples = []u16{len: count, @allocator: d.alloc}
		} else {
			c.coefs = []i16{len: count * 64, @allocator: d.alloc}
		}
	}
}

fn (d &Decoder) read_quant_tables(body int, end int) ! {
	at := body
	for at < end {
		precision := int(d.data[at]) >> 4
		index := int(d.data[at]) & 15
		size := if precision == 0 { 64 } else { 128 }
		if precision > 1 || index > 3 || at + 1 + size > end {
			return error('jpeg: invalid DQT marker'@error)
		}
		at++
		for i in 0..64 {
			value := if precision == 0 { int(d.data[at + i]) } else { d.read_u16(at + i * 2) }
			d.quant[index].values[c_zigzag[i]] = value
		}
		d.quant_defined[index] = true
		at += size
	}
}

fn (d &Decoder) read_huffman_tables(body int, end int) ! {
	at := body
	for at < end {
		if at + 17 > end {
			return error('jpeg: invalid DHT marker'@error)
		}
		class := int(d.data[at]) >> 4
		index := int(d.data[at]) & 15
		if class > 1 || index > 3 {
			return error('jpeg: invalid DHT marker'@error)
		}
		total := 0
		for i in 0..16 {
			total += int(d.data[at + 1 + i])
		}
		if total > 256 || at + 17 + total > end {
			return error('jpeg: invalid DHT marker'@error)
		}
		t := if class == 0 { &d.dc_tables[index] } else { &d.ac_tables[index] }
		build_huffman_table(t, d.data, at + 1, at + 17)!
		at += 17 + total
	}
}

// build_huffman_table builds `t` from 16 code counts at `counts` and symbols at `values` in `data`.
fn build_huffman_table(t &HuffTable, data []u8, counts int, values int) ! {
	for i in 0..512 {
		t.lookup[i] = 0
	}
	code := 0
	k := 0
	for len in 1..17 {
		count := int(data[counts + len - 1])
		t.val_offset[len] = k - code
		for _ in 0..count {
			if code >= 1 << len {
				return error('jpeg: invalid Huffman table'@error)
			}
			symbol := data[values + k]
			t.values[k] = symbol
			if len <= c_lookup_bits {
				// all lookup indexes starting with the code
				shift := c_lookup_bits - len
				for fill in 0..1 << shift {
					t.lookup[(code << shift) | fill] = u16((len << 8) | int(symbol))
				}
			}
			code++
			k++
		}
		t.max_code[len] = if count > 0 { code - 1 } else { -1 }
		code <<= 1
	}
	t.max_code[17] = 0x7FFFFFFF
	t.is_defined = true
}

fn (d &Decoder) read_arith_conditioning(body int, end int) ! {
	if (end - body) % 2 != 0 {
		return error('jpeg: invalid DAC marker'@error)
	}
	for at := body; at < end; at += 2 {
		class := int(d.data[at]) >> 4
		index := int(d.data[at]) & 15
		value := int(d.data[at + 1])
		if class > 1 || index > 3 {
			return error('jpeg: invalid DAC marker'@error)
		}
		if class == 0 {
			low := value & 15
			high := value >> 4
			if low > high {
				return error('jpeg: invalid DAC marker'@error)
			}
			d.arith_dc_low[index] = low
			d.arith_dc_high[index] = high
		} else {
			if value < 1 || value > 63 {
				return error('jpeg: invalid DAC marker'@error)
			}
			d.arith_ac_k[index] = value
		}
	}
}

fn (d &Decoder) read_scan_header(body int, end int) ! {
	count := if end > body { int(d.data[body]) } else { 0 }
	if count < 1 || count > d.comp_count || end - body != 4 + count * 2 {
		return error('jpeg: invalid scan header'@error)
	}
	d.scan_count = count
	blocks := 0
	for i in 0..count {
		id := int(d.data[body + 1 + i * 2])
		tables := int(d.data[body + 2 + i * 2])
		index := -1
		for k in 0..d.comp_count {
			if d.comps[k].id == id {
				index = k
				break
			}
		}
		if index < 0 {
			return error('jpeg: scan component ${id} is not in the frame'@error)
		}
		for k in 0..i {
			if d.scan_comps[k] == index {
				return error('jpeg: scan component ${id} is repeated'@error)
			}
		}
		d.scan_comps[i] = index
		c := &d.comps[index]
		c.dc_table = tables >> 4
		c.ac_table = tables & 15
		if c.dc_table > 3 || c.ac_table > 3 {
			return error('jpeg: invalid table index in scan header'@error)
		}
		blocks += c.h * c.v
	}
	if count > 1 && blocks > c_max_blocks_in_mcu {
		return error('jpeg: too many blocks in an MCU'@error)
	}
	at := body + 1 + count * 2
	d.ss = int(d.data[at])
	d.se = int(d.data[at + 1])
	d.ah = int(d.data[at + 2]) >> 4
	d.al = int(d.data[at + 2]) & 15
	d.check_scan_parameters()!
	if !d.is_allocated {
		d.allocate_components()
	}
	if d.process != .lossless {
		for i in 0..count {
			c := &d.comps[d.scan_comps[i]]
			if !c.has_quant {
				if !d.quant_defined[c.quant_index] {
					return error('jpeg: quantization table ${c.quant_index} is not defined'@error)
				}
				c.quant = d.quant[c.quant_index]
				c.has_quant = true
			}
		}
	}
}

fn (d &Decoder) check_scan_parameters() ! {
	if d.process == .lossless {
		if d.ss < 1 || d.ss > 7 || d.ah != 0 || d.al >= d.precision {
			return error('jpeg: invalid lossless scan parameters'@error)
		}
		d.mode = .huffman_lossless
	} else if d.process == .progressive {
		if d.ss == 0 {
			if d.se != 0 {
				return error('jpeg: invalid progressive DC scan'@error)
			}
		} else if d.se < d.ss || d.se > 63 || d.scan_count != 1 {
			return error('jpeg: invalid progressive AC scan'@error)
		}
		if (d.ah != 0 && d.al != d.ah - 1) || d.al > 13 {
			return error('jpeg: invalid successive approximation in scan'@error)
		}
		is_dc := d.ss == 0
		is_first := d.ah == 0
		if d.is_arithmetic {
			if is_dc {
				d.mode = if is_first { .arith_dc_first } else { .arith_dc_refine }
			} else {
				d.mode = if is_first { .arith_ac_first } else { .arith_ac_refine }
			}
		} else if is_dc {
			d.mode = if is_first { .huffman_dc_first } else { .huffman_dc_refine }
		} else {
			d.mode = if is_first { .huffman_ac_first } else { .huffman_ac_refine }
		}
	} else {
		// sequential scans always contain all 64 coefficients
		d.ss = 0
		d.se = 63
		d.ah = 0
		d.al = 0
		d.mode = if d.is_arithmetic { .arith_sequential } else { .huffman_sequential }
	}
	if d.is_arithmetic {
		return
	}
	needs_dc := d.mode == .huffman_sequential || d.mode == .huffman_dc_first || d.mode == .huffman_lossless
	needs_ac := d.mode == .huffman_sequential || d.mode == .huffman_ac_first || d.mode == .huffman_ac_refine
	for i in 0..d.scan_count {
		c := &d.comps[d.scan_comps[i]]
		if (needs_dc && !d.dc_tables[c.dc_table].is_defined) || (needs_ac && !d.ac_tables[c.ac_table].is_defined) {
			return error('jpeg: Huffman table of scan component ${c.id} is not defined'@error)
		}
	}
}

fn (d &Decoder) reset_entropy_input() {
	d.acc = 0
	d.nbits = 0
	d.fake_bytes = 0
	d.marker_hit = false
	d.eobrun = 0
	for i in 0..d.scan_count {
		c := &d.comps[d.scan_comps[i]]
		c.dc_pred = 0
	}
	if d.is_arithmetic {
		d.reset_arith()
	}
}

// check_entropy_input checks that the entropy decoder has not used bits past the scan data.
fn (d &Decoder) check_entropy_input() ! {
	if d.is_corrupt {
		return error('jpeg: corrupt entropy coded data'@error)
	}
	if d.is_arithmetic {
		if d.is_data_end {
			return error('jpeg: entropy coded data is truncated'@error)
		}
	} else if d.nbits < d.fake_bytes * 8 {
		if d.is_data_end {
			return error('jpeg: entropy coded data is truncated'@error)
		}
		return error('jpeg: corrupt entropy coded data'@error)
	}
}

fn (d &Decoder) process_restart() ! {
	d.check_entropy_input()!
	marker := d.next_marker()
	if marker < c_marker_rst0 || marker >= c_marker_rst0 + 8 {
		return error('jpeg: missing RST marker'@error)
	}
	d.reset_entropy_input()
}

fn (d &Decoder) decode_scan() ! {
	d.reset_entropy_input()
	restarts_left := d.restart_interval
	if d.scan_count == 1 {
		c := &d.comps[d.scan_comps[0]]
		units_x := div_ceil(c.width, d.block_size)
		units_y := div_ceil(c.height, d.block_size)
		for y in 0..units_y {
			for x in 0..units_x {
				if d.restart_interval > 0 {
					if restarts_left == 0 {
						d.process_restart()!
						restarts_left = d.restart_interval
						c.first_row = y
						c.first_col = x
					}
					restarts_left--
				}
				d.decode_unit(c, 0, x, y)
			}
			d.check_entropy_input()!
		}
	} else {
		for my in 0..d.mcus_y {
			for mx in 0..d.mcus_x {
				if d.restart_interval > 0 {
					if restarts_left == 0 {
						d.process_restart()!
						restarts_left = d.restart_interval
						for i in 0..d.scan_count {
							c := &d.comps[d.scan_comps[i]]
							c.first_row = my * c.v
							c.first_col = mx * c.h
						}
					}
					restarts_left--
				}
				for i in 0..d.scan_count {
					c := &d.comps[d.scan_comps[i]]
					for v in 0..c.v {
						for h in 0..c.h {
							d.decode_unit(c, i, mx * c.h + h, my * c.v + v)
						}
					}
				}
			}
			d.check_entropy_input()!
		}
	}
	d.check_entropy_input()!
	for i in 0..d.scan_count {
		c := &d.comps[d.scan_comps[i]]
		c.first_row = 0
		c.first_col = 0
	}
}

// decode_unit decodes block (or lossless sample) `x`, `y` of component `c`, scan component `ci`.
fn (d &Decoder) decode_unit(c &Component, ci int, x int, y int) {
	at := (y * c.blocks_x + x) * 64
	match d.mode {
		.huffman_sequential { d.decode_block_sequential(c, at) }
		.huffman_dc_first { d.decode_dc_first(c, at) }
		.huffman_dc_refine { d.decode_dc_refine(c, at) }
		.huffman_ac_first { d.decode_ac_first(c, at) }
		.huffman_ac_refine { d.decode_ac_refine(c, at) }
		.huffman_lossless { d.decode_lossless_sample(c, x, y) }
		.arith_sequential { d.arith_decode_sequential(c, ci, at) }
		.arith_dc_first { d.arith_decode_dc_first(c, ci, at) }
		.arith_dc_refine { d.arith_decode_dc_refine(c, at) }
		.arith_ac_first { d.arith_decode_ac_first(c, at) }
		.arith_ac_refine { d.arith_decode_ac_refine(c, at) }
	}
}

// fill_bits adds bytes of entropy coded data to `d.acc`, or zero bytes at a marker or the end of the data.
fn (d &Decoder) fill_bits() {
	for d.nbits <= 56 {
		value := 0
		if d.marker_hit {
			d.fake_bytes++
		} else if d.pos >= d.data.len {
			d.marker_hit = true
			d.is_data_end = true
			d.fake_bytes++
		} else {
			value = int(d.data[d.pos])
			if value != 0xFF {
				d.pos++
			} else if d.pos + 1 < d.data.len && d.data[d.pos + 1] == 0 {
				d.pos += 2
			} else {
				if d.pos + 1 >= d.data.len {
					d.is_data_end = true
				}
				d.marker_hit = true
				d.fake_bytes++
				value = 0
			}
		}
		d.acc = (d.acc << 8) | u64(value)
		d.nbits += 8
	}
}

@[inline]
fn (d &Decoder) get_bits(n int) int {
	if d.nbits < n {
		d.fill_bits()
	}
	d.nbits -= n
	return int(d.acc >> u64(d.nbits)) & ((1 << n) - 1)
}

@[inline]
fn (d &Decoder) get_bit() int {
	if d.nbits < 1 {
		d.fill_bits()
	}
	d.nbits--
	return int(d.acc >> u64(d.nbits)) & 1
}

// receive_extend returns the `s` bit signed value of the next `s` bits.
@[inline]
fn (d &Decoder) receive_extend(s int) int {
	if s == 0 {
		return 0
	}
	value := d.get_bits(s)
	if value < 1 << (s - 1) {
		return value - (1 << s) + 1
	}
	return value
}

fn (d &Decoder) decode_huffman(t &HuffTable) int {
	if d.nbits < 16 {
		d.fill_bits()
	}
	entry := int(t.lookup[int(d.acc >> u64(d.nbits - c_lookup_bits)) & ((1 << c_lookup_bits) - 1)])
	if entry != 0 {
		d.nbits -= entry >> 8
		return entry & 0xFF
	}
	window := int(d.acc >> u64(d.nbits - 16)) & 0xFFFF
	for len in c_lookup_bits + 1..17 {
		code := window >> (16 - len)
		if code <= t.max_code[len] {
			d.nbits -= len
			return int(t.values[(code + t.val_offset[len]) & 0xFF])
		}
	}
	d.is_corrupt = true
	return 0
}

fn (d &Decoder) decode_block_sequential(c &Component, at int) {
	dc_table := &d.dc_tables[c.dc_table]
	ac_table := &d.ac_tables[c.ac_table]
	c.dc_pred += d.receive_extend(d.decode_huffman(dc_table))
	c.coefs[at] = i16(c.dc_pred)
	for k := 1; k < 64; k++ {
		symbol := d.decode_huffman(ac_table)
		run := symbol >> 4
		size := symbol & 15
		if size != 0 {
			k += run
			c.coefs[at + c_zigzag[k]] = i16(d.receive_extend(size))
		} else {
			if run != 15 {
				break
			}
			k += 15
		}
	}
}

fn (d &Decoder) decode_dc_first(c &Component, at int) {
	c.dc_pred += d.receive_extend(d.decode_huffman(&d.dc_tables[c.dc_table]))
	c.coefs[at] = i16(c.dc_pred << d.al)
}

fn (d &Decoder) decode_dc_refine(c &Component, at int) {
	if d.get_bit() != 0 {
		c.coefs[at] = i16(int(c.coefs[at]) | (1 << d.al))
	}
}

fn (d &Decoder) decode_ac_first(c &Component, at int) {
	if d.eobrun > 0 {
		d.eobrun--
		return
	}
	table := &d.ac_tables[c.ac_table]
	for k := d.ss; k <= d.se; k++ {
		symbol := d.decode_huffman(table)
		run := symbol >> 4
		size := symbol & 15
		if size != 0 {
			k += run
			c.coefs[at + c_zigzag[k]] = i16(d.receive_extend(size) * (1 << d.al))
		} else if run == 15 {
			k += 15
		} else {
			d.eobrun = (1 << run) - 1
			if run > 0 {
				d.eobrun += d.get_bits(run)
			}
			break
		}
	}
}

// refine_coef adds a correction bit to the nonzero coefficient at `index`.
@[inline]
fn (d &Decoder) refine_coef(c &Component, index int) {
	if d.get_bit() != 0 {
		value := int(c.coefs[index])
		bit := 1 << d.al
		if value & bit == 0 {
			c.coefs[index] = i16(if value >= 0 { value + bit } else { value - bit })
		}
	}
}

fn (d &Decoder) decode_ac_refine(c &Component, at int) {
	k := d.ss
	if d.eobrun == 0 {
		table := &d.ac_tables[c.ac_table]
		for k <= d.se {
			symbol := d.decode_huffman(table)
			run := symbol >> 4
			size := symbol & 15
			value := 0
			if size != 0 {
				if size != 1 {
					d.is_corrupt = true
					return
				}
				value = if d.get_bit() != 0 { 1 << d.al } else { -1 << d.al }
			} else if run != 15 {
				d.eobrun = 1 << run
				if run > 0 {
					d.eobrun += d.get_bits(run)
				}
				break
			}
			// skip `run` zero coefficients, refining the nonzero ones on the way
			for k <= d.se {
				index := at + c_zigzag[k]
				if c.coefs[index] != 0 {
					d.refine_coef(c, index)
				} else {
					if run == 0 {
						break
					}
					run--
				}
				k++
			}
			if value != 0 {
				if k > d.se {
					d.is_corrupt = true
					return
				}
				c.coefs[at + c_zigzag[k]] = i16(value)
			}
			k++
		}
	}
	if d.eobrun > 0 {
		for k <= d.se {
			index := at + c_zigzag[k]
			if c.coefs[index] != 0 {
				d.refine_coef(c, index)
			}
			k++
		}
		d.eobrun--
	}
}

fn (d &Decoder) decode_lossless_sample(c &Component, x int, y int) {
	symbol := d.decode_huffman(&d.dc_tables[c.dc_table])
	diff := 0
	if symbol == 16 {
		diff = 32768
	} else if symbol > 16 {
		d.is_corrupt = true
	} else {
		diff = d.receive_extend(symbol)
	}
	d.store_lossless_sample(c, x, y, diff)
}

// store_lossless_sample stores sample `x`, `y` of `c` from difference `diff` to its prediction.
fn (d &Decoder) store_lossless_sample(c &Component, x int, y int, diff int) {
	stride := c.blocks_x
	at := y * stride + x
	prediction := 0
	if y == c.first_row && x == c.first_col {
		prediction = 1 << (d.precision - d.al - 1)
	} else if y == c.first_row {
		prediction = int(c.samples[at - 1])
	} else if x == 0 {
		prediction = int(c.samples[at - stride])
	} else {
		left := int(c.samples[at - 1])
		up := int(c.samples[at - stride])
		up_left := int(c.samples[at - stride - 1])
		prediction = match d.ss {
			1 { left }
			2 { up }
			3 { up_left }
			4 { left + up - up_left }
			5 { left + ((up - up_left) >> 1) }
			6 { up + ((left - up_left) >> 1) }
			else { (left + up) >> 1 }
		}
	}
	c.samples[at] = u16((prediction + diff) & 0xFFFF)
}
