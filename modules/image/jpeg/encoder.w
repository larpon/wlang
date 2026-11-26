// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import image
$import mem
$import os

c_max_correction_bits :: 1000 // buffered correction bits of a progressive AC refinement scan
c_jfif_app0 :: [16]u8{0, 16, `J`, `F`, `I`, `F`, 0, 1, 1, 0, 0, 1, 0, 1, 0, 0} // JFIF 1.01 APP0 segment, 1:1 aspect ratio

// Subsampling is the chroma resolution of an encoded color image.
pub enum Subsampling {
	yuv444 // full chroma resolution
	yuv422 // half horizontal chroma resolution
	yuv420 // half horizontal and half vertical chroma resolution
}

// EncodeConfig configures `encode` and `write_file`.
@[params]
pub struct EncodeConfig {
	quality          int = 90 // 1 (smallest file) .. 100 (best quality)
	subsampling      Subsampling = .yuv420
	progressive      bool
	optimize_huffman bool // use Huffman tables made for the image instead of the standard tables
	restart_interval int // MCUs between restart markers, 0 for no restart markers
	grayscale        bool // encode only the luminance
	allocator        mem.Allocator
}

struct EncTable {
	codes  [256]int
	sizes  [256]int
	bits   [17]int // code count of each length
	values [256]u8
	count  int // symbol count
	is_new bool // `true` if the table is not written to the file yet
}

struct EncComponent {
	id       int
	h        int
	v        int
	table    int // quantization and Huffman table index
	width    int // samples per row
	height   int // sample rows
	blocks_w int // blocks per row with image samples
	blocks_h int
	blocks_x int // blocks per row of `coefs`, a multiple of `h`
	blocks_y int
	coefs    []i16 // 64 quantized coefficients in natural order of all blocks
	dc_pred  int
}

struct SymbolCounts {
	values [257]i64
}

struct Scan {
	comps [3]int
	count int
	ss    int
	se    int
	ah    int
	al    int
}

struct Encoder {
	out              []u8
	acc              u64
	nbits            int
	alloc            mem.Allocator
	comps            [3]EncComponent
	comp_count       int
	max_h            int
	max_v            int
	mcus_x           int
	mcus_y           int
	quant            [2]Quant
	dc_tables        [2]EncTable
	ac_tables        [2]EncTable
	restart_interval int
	// scan
	scan             Scan
	is_counting      bool // count symbols instead of writing them
	dc_counts        [2]SymbolCounts
	ac_counts        [2]SymbolCounts
	eobrun           int
	correction_bits  []u8 // correction bits of the blocks in `eobrun`
	block_bits       []u8 // correction bits of the current block
	ac_table         int // table of the progressive AC scan
	has_dri          bool
}

// encode encodes `im` to JPEG file bytes, alpha is ignored.
pub fn encode(im &image.Image, config EncodeConfig) ![]u8 {
	if im.width <= 0 || im.height <= 0 || im.width > 65535 || im.height > 65535
		|| im.pixels.len != im.width * im.height * 4 {
		return error('jpeg: cannot encode an image of size ${im.width}x${im.height} with ${im.pixels.len} bytes'@error)
	}
	if config.quality < 1 || config.quality > 100 {
		return error('jpeg: invalid quality ${config.quality}, expected 1 to 100'@error)
	}
	if config.restart_interval < 0 || config.restart_interval > 65535 {
		return error('jpeg: invalid restart interval ${config.restart_interval}, expected 0 to 65535'@error)
	}
	alloc :: __pick_allocator(config.allocator, context.@allocator)
	e := &Encoder{
		out:              []u8{cap: im.width * im.height / 2 + 1024, @allocator: alloc}
		alloc:            alloc
		restart_interval: config.restart_interval
		correction_bits:  []u8{cap: c_max_correction_bits, @allocator: alloc}
		block_bits:       []u8{cap: 64, @allocator: alloc}
		@allocator:       alloc
	}
	defer {
		for i in 0..e.comp_count {
			e.comps[i].coefs.free()
		}
		e.correction_bits.free()
		e.block_bits.free()
		alloc.free(e)
	}
	e.setup_components(im.width, im.height, config)
	e.setup_quant(config.quality)
	e.make_coefficients(im)
	e.write_headers(im.width, im.height, config.progressive)
	if config.progressive {
		e.write_progressive_scans()
	} else {
		scan := Scan{
			count: e.comp_count
			se:    63
		}
		for i in 0..e.comp_count {
			scan.comps[i] = i
		}
		if !config.optimize_huffman {
			e.set_std_tables()
		}
		e.write_scan(&scan, config.optimize_huffman)
	}
	e.write_marker(c_marker_eoi)
	return e.out
}

// write_file writes `im` to JPEG file `path`, see `encode`.
pub fn write_file(path string, im &image.Image, config EncodeConfig) ! {
	alloc :: __pick_allocator(config.allocator, context.@allocator)
	data := encode(im, EncodeConfig{
		...config
		allocator: alloc
	})!
	defer {
		data.free()
	}
	os.write_bytes(path, data, alloc)!
}

fn (e &Encoder) setup_components(width int, height int, config EncodeConfig) {
	e.comp_count = if config.grayscale { 1 } else { 3 }
	luma_h := if config.grayscale || config.subsampling == .yuv444 { 1 } else { 2 }
	luma_v := if !config.grayscale && config.subsampling == .yuv420 { 2 } else { 1 }
	e.max_h = luma_h
	e.max_v = luma_v
	e.mcus_x = div_ceil(width, luma_h * 8)
	e.mcus_y = div_ceil(height, luma_v * 8)
	for i in 0..e.comp_count {
		c := &e.comps[i]
		c.id = i + 1
		c.h = if i == 0 { luma_h } else { 1 }
		c.v = if i == 0 { luma_v } else { 1 }
		c.table = if i == 0 { 0 } else { 1 }
		c.width = div_ceil(width * c.h, luma_h)
		c.height = div_ceil(height * c.v, luma_v)
		c.blocks_w = div_ceil(c.width, 8)
		c.blocks_h = div_ceil(c.height, 8)
		if e.comp_count == 1 {
			c.blocks_x = c.blocks_w
			c.blocks_y = c.blocks_h
		} else {
			c.blocks_x = e.mcus_x * c.h
			c.blocks_y = e.mcus_y * c.v
		}
		c.coefs = []i16{len: c.blocks_x * c.blocks_y * 64, @allocator: e.alloc}
	}
}

fn (e &Encoder) setup_quant(quality int) {
	scale := if quality < 50 { 5000 / quality } else { 200 - quality * 2 }
	for i in 0..64 {
		e.quant[0].values[i] = scale_quant(c_std_luma_quant[i], scale)
		e.quant[1].values[i] = scale_quant(c_std_chroma_quant[i], scale)
	}
}

fn scale_quant(value int, scale int) int {
	scaled := (value * scale + 50) / 100
	if scaled < 1 {
		return 1
	}
	if scaled > 255 {
		return 255
	}
	return scaled
}

fn (e &Encoder) make_coefficients(im &image.Image) {
	width := im.width
	height := im.height
	// full resolution YCbCr samples, like libjpeg `jccolor.c`
	full := [][]u8{len: e.comp_count, @allocator: e.alloc}
	for i in 0..e.comp_count {
		full[i] = []u8{len: width * height, @allocator: e.alloc}
	}
	defer {
		for i in 0..e.comp_count {
			full[i].free()
		}
		full.free()
	}
	half :: 1 << 15
	offset :: 128 << 16
	for i in 0..width * height {
		r := int(im.pixels[i * 4])
		g := int(im.pixels[i * 4 + 1])
		b := int(im.pixels[i * 4 + 2])
		full[0][i] = u8((19595 * r + 38470 * g + 7471 * b + half) >> 16)
		if e.comp_count == 3 {
			full[1][i] = u8((-11059 * r - 21709 * g + 32768 * b + offset + half - 1) >> 16)
			full[2][i] = u8((32768 * r - 27439 * g - 5329 * b + offset + half - 1) >> 16)
		}
	}
	ws := Workspace{}
	for i in 0..e.comp_count {
		c := &e.comps[i]
		plane := e.downsample(c, full[i], width, height)
		stride := c.blocks_w * 8
		quant := &e.quant[c.table]
		for by in 0..c.blocks_h {
			for bx in 0..c.blocks_w {
				for row in 0..8 {
					for col in 0..8 {
						ws.values[row * 8 + col] = int(plane[(by * 8 + row) * stride + bx * 8 + col]) - 128
					}
				}
				fdct_block(&ws)
				at := (by * c.blocks_x + bx) * 64
				for k in 0..64 {
					c.coefs[at + k] = i16(quantize(ws.values[k], quant.values[k] * 8))
				}
			}
		}
		plane.free()
		e.fill_dummy_blocks(c)
	}
}

fn quantize(value int, divisor int) int {
	if value < 0 {
		return -((-value + (divisor >> 1)) / divisor)
	}
	return (value + (divisor >> 1)) / divisor
}

// downsample returns the `c.blocks_w * 8` x `c.blocks_h * 8` samples of `c` from full resolution `full`.
// The edges are repeated and the samples are averaged with the alternating bias of libjpeg `jcsample.c`.
fn (e &Encoder) downsample(c &EncComponent, full []u8, width int, height int) []u8 {
	ratio_h := e.max_h / c.h
	ratio_v := e.max_v / c.v
	stride := c.blocks_w * 8
	rows := c.blocks_h * 8
	plane := []u8{len: stride * rows, @allocator: e.alloc}
	// libjpeg repeats the last image row to a multiple of `max_v` rows, then the last downsampled row
	last_row := div_ceil(height, e.max_v) * e.max_v / ratio_v - 1
	for y in 0..rows {
		sy := if y < last_row { y } else { last_row }
		for x in 0..stride {
			sum := 0
			for dy in 0..ratio_v {
				full_y := sy * ratio_v + dy
				row := (if full_y < height { full_y } else { height - 1 }) * width
				for dx in 0..ratio_h {
					full_x := x * ratio_h + dx
					sum += int(full[row + if full_x < width { full_x } else { width - 1 }])
				}
			}
			plane[y * stride + x] = if ratio_h == 1 && ratio_v == 1 {
				u8(sum)
			} else if ratio_v == 1 {
				u8((sum + (x & 1)) >> 1)
			} else {
				u8((sum + 1 + (x & 1)) >> 2)
			}
		}
	}
	return plane
}

// fill_dummy_blocks sets the blocks of `c` outside the image to the DC of the last block to their left or above.
fn (e &Encoder) fill_dummy_blocks(c &EncComponent) {
	for by in 0..c.blocks_y {
		for bx in 0..c.blocks_x {
			if bx < c.blocks_w && by < c.blocks_h {
				continue
			}
			from := if by < c.blocks_h {
				by * c.blocks_x + c.blocks_w - 1
			} else {
				(by - 1) * c.blocks_x + (bx / c.h) * c.h + c.h - 1
			}
			c.coefs[(by * c.blocks_x + bx) * 64] = c.coefs[from * 64]
		}
	}
}

@[inline]
fn (e &Encoder) write_byte(value int) {
	e.out << u8(value)
}

fn (e &Encoder) write_u16(value int) {
	e.out << u8(value >> 8)
	e.out << u8(value)
}

fn (e &Encoder) write_marker(marker int) {
	e.out << u8(0xFF)
	e.out << u8(marker)
}

fn (e &Encoder) write_headers(width int, height int, is_progressive bool) {
	e.write_marker(c_marker_soi)
	e.write_marker(c_marker_app0)
	for value in c_jfif_app0 {
		e.out << value
	}
	for t in 0..if e.comp_count == 1 { 1 } else { 2 } {
		e.write_marker(c_marker_dqt)
		e.write_u16(67)
		e.write_byte(t)
		for i in 0..64 {
			e.write_byte(e.quant[t].values[c_zigzag[i]])
		}
	}
	e.write_marker(if is_progressive { c_marker_sof2 } else { c_marker_sof0 })
	e.write_u16(8 + 3 * e.comp_count)
	e.write_byte(8)
	e.write_u16(height)
	e.write_u16(width)
	e.write_byte(e.comp_count)
	for i in 0..e.comp_count {
		c := &e.comps[i]
		e.write_byte(c.id)
		e.write_byte((c.h << 4) | c.v)
		e.write_byte(c.table)
	}
}

// write_progressive_scans writes the scans of the libjpeg `jpeg_simple_progression` script.
fn (e &Encoder) write_progressive_scans() {
	if e.comp_count == 3 {
		e.write_progressive_scan(-1, 0, 0, 0, 1)
		e.write_progressive_scan(0, 1, 5, 0, 2)
		e.write_progressive_scan(2, 1, 63, 0, 1)
		e.write_progressive_scan(1, 1, 63, 0, 1)
		e.write_progressive_scan(0, 6, 63, 0, 2)
		e.write_progressive_scan(0, 1, 63, 2, 1)
		e.write_progressive_scan(-1, 0, 0, 1, 0)
		e.write_progressive_scan(2, 1, 63, 1, 0)
		e.write_progressive_scan(1, 1, 63, 1, 0)
		e.write_progressive_scan(0, 1, 63, 1, 0)
	} else {
		e.write_progressive_scan(0, 0, 0, 0, 1)
		e.write_progressive_scan(0, 1, 5, 0, 2)
		e.write_progressive_scan(0, 6, 63, 0, 2)
		e.write_progressive_scan(0, 1, 63, 2, 1)
		e.write_progressive_scan(0, 0, 0, 1, 0)
		e.write_progressive_scan(0, 1, 63, 1, 0)
	}
}

// write_progressive_scan writes one scan of component `comp`, or of all components if `comp` is -1.
fn (e &Encoder) write_progressive_scan(comp int, ss int, se int, ah int, al int) {
	scan := Scan{
		ss: ss
		se: se
		ah: ah
		al: al
	}
	if comp < 0 {
		scan.count = e.comp_count
		for i in 0..e.comp_count {
			scan.comps[i] = i
		}
	} else {
		scan.count = 1
		scan.comps[0] = comp
	}
	e.write_scan(&scan, !(ss == 0 && ah != 0))
}

// write_scan writes scan `scan`, with Huffman tables made from the symbol counts of the scan if `is_optimized`.
fn (e &Encoder) write_scan(scan &Scan, is_optimized bool) {
	e.scan = *scan
	is_dc := scan.ss == 0
	is_sequential := scan.se == 63 && is_dc
	if is_optimized {
		for t in 0..2 {
			e.dc_counts[t] = SymbolCounts{}
			e.ac_counts[t] = SymbolCounts{}
		}
		e.is_counting = true
		e.encode_scan()
		e.is_counting = false
		for i in 0..scan.count {
			t := e.comps[scan.comps[i]].table
			if is_dc && !e.dc_tables[t].is_new {
				make_optimal_table(&e.dc_tables[t], &e.dc_counts[t])
			}
			if (!is_dc || is_sequential) && !e.ac_tables[t].is_new {
				make_optimal_table(&e.ac_tables[t], &e.ac_counts[t])
			}
		}
	}
	// Huffman tables, a progressive DC refinement scan has none
	for i in 0..scan.count {
		t := e.comps[scan.comps[i]].table
		if is_dc && scan.ah == 0 {
			e.write_huffman_table(0, t)
		}
		if !is_dc || is_sequential {
			e.write_huffman_table(1, t)
		}
	}
	if e.restart_interval > 0 && !e.has_dri {
		e.has_dri = true
		e.write_marker(c_marker_dri)
		e.write_u16(4)
		e.write_u16(e.restart_interval)
	}
	e.write_marker(c_marker_sos)
	e.write_u16(6 + 2 * scan.count)
	e.write_byte(scan.count)
	for i in 0..scan.count {
		c := &e.comps[scan.comps[i]]
		e.write_byte(c.id)
		dc := if is_dc && (is_sequential || scan.ah == 0) { c.table } else { 0 }
		ac := if !is_dc || is_sequential { c.table } else { 0 }
		e.write_byte((dc << 4) | ac)
	}
	e.write_byte(scan.ss)
	e.write_byte(scan.se)
	e.write_byte((scan.ah << 4) | scan.al)
	e.encode_scan()
	e.flush_bits()
}

fn (e &Encoder) write_huffman_table(class int, index int) {
	t := if class == 0 { &e.dc_tables[index] } else { &e.ac_tables[index] }
	if !t.is_new {
		return
	}
	t.is_new = false
	e.write_marker(c_marker_dht)
	e.write_u16(19 + t.count)
	e.write_byte((class << 4) | index)
	for len in 1..17 {
		e.write_byte(t.bits[len])
	}
	for i in 0..t.count {
		e.out << t.values[i]
	}
}

fn (e &Encoder) set_std_tables() {
	for t in 0..2 {
		dc := &e.dc_tables[t]
		ac := &e.ac_tables[t]
		for len in 1..17 {
			dc.bits[len] = int(if t == 0 { c_std_dc_luma_bits[len - 1] } else { c_std_dc_chroma_bits[len - 1] })
			ac.bits[len] = int(if t == 0 { c_std_ac_luma_bits[len - 1] } else { c_std_ac_chroma_bits[len - 1] })
		}
		dc.count = 12
		for i in 0..12 {
			dc.values[i] = c_std_dc_values[i]
		}
		ac.count = 162
		for i in 0..162 {
			ac.values[i] = if t == 0 { c_std_ac_luma_values[i] } else { c_std_ac_chroma_values[i] }
		}
		assign_codes(dc)
		assign_codes(ac)
	}
}

fn assign_codes(t &EncTable) {
	code := 0
	k := 0
	for len in 1..17 {
		for _ in 0..t.bits[len] {
			symbol := int(t.values[k])
			t.codes[symbol] = code
			t.sizes[symbol] = len
			code++
			k++
		}
		code <<= 1
	}
	t.is_new = true
}

// make_optimal_table sets `t` to the Huffman codes of symbol counts `counts` with libjpeg `jpeg_gen_optimal_table`.
fn make_optimal_table(t &EncTable, counts &SymbolCounts) {
	freq := [257]i64{}
	for i in 0..256 {
		freq[i] = counts.values[i]
	}
	// one code point is reserved, so no code is all ones
	freq[256] = 1
	code_size := [257]int{}
	others := [257]int{init: -1}
	used := [257]int{}
	used_count := 0
	for i in 0..257 {
		if freq[i] != 0 {
			used[used_count] = i
			used_count++
		}
	}
	for {
		// the two smallest nonzero counts, the larger symbol on ties
		c1 := -1
		smallest := i64(1) << 62
		for u in 0..used_count {
			i := used[u]
			if freq[i] != 0 && freq[i] <= smallest {
				smallest = freq[i]
				c1 = i
			}
		}
		c2 := -1
		smallest = i64(1) << 62
		for u in 0..used_count {
			i := used[u]
			if freq[i] != 0 && freq[i] <= smallest && i != c1 {
				smallest = freq[i]
				c2 = i
			}
		}
		if c2 < 0 {
			break
		}
		freq[c1] += freq[c2]
		freq[c2] = 0
		code_size[c1]++
		for others[c1] >= 0 {
			c1 = others[c1]
			code_size[c1]++
		}
		others[c1] = c2
		code_size[c2]++
		for others[c2] >= 0 {
			c2 = others[c2]
			code_size[c2]++
		}
	}
	bits := [258]int{}
	for i in 0..257 {
		if code_size[i] > 0 {
			bits[code_size[i]]++
		}
	}
	// JPEG limits codes to 16 bits, move the longer codes up the tree
	longest := 257
	for longest > 16 {
		for bits[longest] > 0 {
			j := longest - 2
			for bits[j] == 0 {
				j--
			}
			bits[longest] -= 2
			bits[longest - 1]++
			bits[j + 1] += 2
			bits[j]--
		}
		longest--
	}
	// remove the reserved code point from the longest codes
	for longest > 0 && bits[longest] == 0 {
		longest--
	}
	bits[longest]--
	for len in 1..17 {
		t.bits[len] = bits[len]
	}
	t.count = 0
	for len in 1..258 {
		for u in 0..used_count {
			symbol := used[u]
			if symbol < 256 && code_size[symbol] == len {
				t.values[t.count] = u8(symbol)
				t.count++
			}
		}
	}
	assign_codes(t)
}

// encode_scan writes the entropy coded data of scan `e.scan`, or counts its symbols if `e.is_counting`.
fn (e &Encoder) encode_scan() {
	scan := &e.scan
	e.eobrun = 0
	e.correction_bits.clear()
	e.block_bits.clear()
	for i in 0..scan.count {
		e.comps[scan.comps[i]].dc_pred = 0
	}
	restarts_left := e.restart_interval
	restart_num := 0
	if scan.count == 1 {
		c := &e.comps[scan.comps[0]]
		for by in 0..c.blocks_h {
			for bx in 0..c.blocks_w {
				if e.restart_interval > 0 {
					if restarts_left == 0 {
						e.write_restart(restart_num)
						restart_num++
						restarts_left = e.restart_interval
					}
					restarts_left--
				}
				e.encode_block(c, (by * c.blocks_x + bx) * 64)
			}
		}
	} else {
		for my in 0..e.mcus_y {
			for mx in 0..e.mcus_x {
				if e.restart_interval > 0 {
					if restarts_left == 0 {
						e.write_restart(restart_num)
						restart_num++
						restarts_left = e.restart_interval
					}
					restarts_left--
				}
				for i in 0..scan.count {
					c := &e.comps[scan.comps[i]]
					for v in 0..c.v {
						for h in 0..c.h {
							e.encode_block(c, ((my * c.v + v) * c.blocks_x + mx * c.h + h) * 64)
						}
					}
				}
			}
		}
	}
	e.write_eobrun()
}

fn (e &Encoder) write_restart(restart_num int) {
	e.write_eobrun()
	if !e.is_counting {
		e.flush_bits()
		e.write_marker(c_marker_rst0 + (restart_num & 7))
	}
	for i in 0..e.scan.count {
		e.comps[e.scan.comps[i]].dc_pred = 0
	}
	e.eobrun = 0
	e.correction_bits.clear()
	e.block_bits.clear()
}

fn (e &Encoder) encode_block(c &EncComponent, at int) {
	scan := &e.scan
	if scan.ss == 0 && scan.se == 63 {
		e.encode_dc(c, int(c.coefs[at]))
		e.encode_ac_first(c, at)
	} else if scan.ss == 0 {
		if scan.ah == 0 {
			e.encode_dc(c, int(c.coefs[at]) >> scan.al)
		} else {
			e.write_bits((int(c.coefs[at]) >> scan.al) & 1, 1)
		}
	} else if scan.ah == 0 {
		e.encode_ac_first(c, at)
	} else {
		e.encode_ac_refine(c, at)
	}
}

// bit_size returns the bits of the magnitude of `value`.
@[inline]
fn bit_size(value int) int {
	magnitude := if value < 0 { -value } else { value }
	size := 0
	for magnitude != 0 {
		size++
		magnitude >>= 1
	}
	return size
}

fn (e &Encoder) encode_dc(c &EncComponent, value int) {
	diff := value - c.dc_pred
	c.dc_pred = value
	size := bit_size(diff)
	e.write_symbol(true, c.table, size)
	if size > 0 {
		e.write_bits(if diff < 0 { diff - 1 } else { diff }, size)
	}
}

fn (e &Encoder) encode_ac_first(c &EncComponent, at int) {
	scan := &e.scan
	ss := if scan.ss == 0 { 1 } else { scan.ss }
	run := 0
	for k in ss..scan.se + 1 {
		coef := int(c.coefs[at + c_zigzag[k]])
		// the point transform divides the magnitude
		magnitude := (if coef < 0 { -coef } else { coef }) >> scan.al
		if magnitude == 0 {
			run++
			continue
		}
		e.write_eobrun()
		for run > 15 {
			e.write_symbol(false, c.table, 0xF0)
			run -= 16
		}
		size := bit_size(magnitude)
		e.write_symbol(false, c.table, (run << 4) | size)
		e.write_bits(if coef < 0 { ~magnitude } else { magnitude }, size)
		run = 0
	}
	if run > 0 {
		if scan.ss == 0 {
			e.write_symbol(false, c.table, 0)
		} else {
			e.ac_table = c.table
			e.eobrun++
			if e.eobrun == 0x7FFF {
				e.write_eobrun()
			}
		}
	}
}

fn (e &Encoder) encode_ac_refine(c &EncComponent, at int) {
	scan := &e.scan
	e.ac_table = c.table
	magnitudes := [64]int{}
	// index of the last coefficient that becomes nonzero in this scan
	last_new := 0
	for k in scan.ss..scan.se + 1 {
		coef := int(c.coefs[at + c_zigzag[k]])
		magnitudes[k] = (if coef < 0 { -coef } else { coef }) >> scan.al
		if magnitudes[k] == 1 {
			last_new = k
		}
	}
	run := 0
	for k in scan.ss..scan.se + 1 {
		magnitude := magnitudes[k]
		if magnitude == 0 {
			run++
			continue
		}
		for run > 15 && k <= last_new {
			e.write_eobrun()
			e.write_symbol(false, c.table, 0xF0)
			run -= 16
			e.write_block_bits()
		}
		if magnitude > 1 {
			e.block_bits << u8(magnitude & 1)
			continue
		}
		e.write_eobrun()
		e.write_symbol(false, c.table, (run << 4) | 1)
		e.write_bits(if c.coefs[at + c_zigzag[k]] < 0 { 0 } else { 1 }, 1)
		e.write_block_bits()
		run = 0
	}
	if run > 0 || e.block_bits.len > 0 {
		e.eobrun++
		for bit in e.block_bits {
			e.correction_bits << bit
		}
		e.block_bits.clear()
		if e.eobrun == 0x7FFF || e.correction_bits.len > c_max_correction_bits - 64 + 1 {
			e.write_eobrun()
		}
	}
}

fn (e &Encoder) write_block_bits() {
	for bit in e.block_bits {
		e.write_bits(int(bit), 1)
	}
	e.block_bits.clear()
}

// write_eobrun writes the pending end of band run and its correction bits.
fn (e &Encoder) write_eobrun() {
	if e.eobrun == 0 {
		return
	}
	size := bit_size(e.eobrun) - 1
	e.write_symbol(false, e.ac_table, size << 4)
	if size > 0 {
		e.write_bits(e.eobrun, size)
	}
	e.eobrun = 0
	for bit in e.correction_bits {
		e.write_bits(int(bit), 1)
	}
	e.correction_bits.clear()
}

@[inline]
fn (e &Encoder) write_symbol(is_dc bool, table int, symbol int) {
	if e.is_counting {
		if is_dc {
			e.dc_counts[table].values[symbol]++
		} else {
			e.ac_counts[table].values[symbol]++
		}
		return
	}
	t := if is_dc { &e.dc_tables[table] } else { &e.ac_tables[table] }
	e.write_bits(t.codes[symbol], t.sizes[symbol])
}

fn (e &Encoder) write_bits(value int, size int) {
	if e.is_counting || size == 0 {
		return
	}
	e.acc = (e.acc << u64(size)) | (u64(value) & ((u64(1) << u64(size)) - 1))
	e.nbits += size
	for e.nbits >= 8 {
		e.nbits -= 8
		byte := u8(e.acc >> u64(e.nbits))
		e.out << byte
		if byte == 0xFF {
			e.out << u8(0)
		}
	}
}

// flush_bits pads the last byte with 1 bits.
fn (e &Encoder) flush_bits() {
	if e.is_counting {
		return
	}
	e.write_bits(0x7F, 7)
	e.acc = 0
	e.nbits = 0
}
