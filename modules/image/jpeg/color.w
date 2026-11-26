// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import image

enum Upsampling {
	none
	h2v1_fancy // triangle filter of 2 samples
	h1v2_fancy // triangle filter of 2 rows
	h2v2_fancy // triangle filter of 2x2 samples
	replicate // integer ratio, each sample is repeated
	nearest // non integer ratio
}

enum ColorTransform {
	gray
	ycc // YCbCr to RGB
	rgb // no transform
	cmyk // inverted CMYK
	ycck // YCCK to CMYK
}

fn upsampling_of(c &Component, max_h int, max_v int) Upsampling {
	if max_h % c.h != 0 || max_v % c.v != 0 {
		return .nearest
	}
	ratio_h := max_h / c.h
	ratio_v := max_v / c.v
	if ratio_h == 1 && ratio_v == 1 {
		return .none
	}
	// the libjpeg "fancy upsampling" of the common ratios
	if ratio_h == 2 && ratio_v == 1 && c.width > 2 {
		return .h2v1_fancy
	}
	if ratio_h == 1 && ratio_v == 2 {
		return .h1v2_fancy
	}
	if ratio_h == 2 && ratio_v == 2 && c.width > 2 {
		return .h2v2_fancy
	}
	return .replicate
}

fn (d &Decoder) make_planes() {
	ws := Workspace{}
	for i in 0..d.comp_count {
		c := &d.comps[i]
		if d.process == .lossless {
			c.stride = c.width
			c.plane = []u8{len: c.width * c.height, @allocator: d.alloc}
			max := (1 << d.precision) - 1
			for y in 0..c.height {
				for x in 0..c.width {
					value := (int(c.samples[y * c.blocks_x + x]) << d.al) & max
					c.plane[y * c.stride + x] = if d.precision == 8 {
						u8(value)
					} else {
						u8((value * 255 + max / 2) / max)
					}
				}
			}
			continue
		}
		blocks_x := div_ceil(c.width, 8)
		blocks_y := div_ceil(c.height, 8)
		c.stride = blocks_x * 8
		c.plane = []u8{len: c.stride * blocks_y * 8, @allocator: d.alloc}
		out := IdctOutput{
			plane:     c.plane
			stride:    c.stride
			precision: d.precision
		}
		for by in 0..blocks_y {
			for bx in 0..blocks_x {
				out.at = by * 8 * c.stride + bx * 8
				idct_block(c.coefs, (by * c.blocks_x + bx) * 64, &c.quant, &ws, &out)
			}
		}
	}
}

fn (d &Decoder) upsample_row(c &Component, y int, row &[]u8) {
	width := d.width
	plane := c.plane
	match c.upsampling {
		.none {
			at := y * c.stride
			for x in 0..width {
				row[x] = plane[at + x]
			}
		}
		.h2v1_fancy {
			at := y * c.stride
			last := c.width - 1
			row[0] = plane[at]
			row[1] = u8((int(plane[at]) * 3 + int(plane[at + 1]) + 2) >> 2)
			for x in 1..last {
				value := int(plane[at + x]) * 3
				row[x * 2] = u8((value + int(plane[at + x - 1]) + 1) >> 2)
				row[x * 2 + 1] = u8((value + int(plane[at + x + 1]) + 2) >> 2)
			}
			value := int(plane[at + last]) * 3
			if last * 2 < width {
				row[last * 2] = u8((value + int(plane[at + last - 1]) + 1) >> 2)
			}
			if last * 2 + 1 < width {
				row[last * 2 + 1] = plane[at + last]
			}
		}
		.h1v2_fancy {
			near := y >> 1
			far := near_row(near, y, c.height)
			bias := if y & 1 == 0 { 1 } else { 2 }
			at := near * c.stride
			far_at := far * c.stride
			for x in 0..width {
				row[x] = u8((int(plane[at + x]) * 3 + int(plane[far_at + x]) + bias) >> 2)
			}
		}
		.h2v2_fancy {
			near := y >> 1
			far := near_row(near, y, c.height)
			at := near * c.stride
			far_at := far * c.stride
			last := c.width - 1
			this_sum := int(plane[at]) * 3 + int(plane[far_at])
			next_sum := int(plane[at + 1]) * 3 + int(plane[far_at + 1])
			row[0] = u8((this_sum * 4 + 8) >> 4)
			row[1] = u8((this_sum * 3 + next_sum + 7) >> 4)
			last_sum := this_sum
			this_sum = next_sum
			for x in 1..last {
				next_sum = int(plane[at + x + 1]) * 3 + int(plane[far_at + x + 1])
				row[x * 2] = u8((this_sum * 3 + last_sum + 8) >> 4)
				row[x * 2 + 1] = u8((this_sum * 3 + next_sum + 7) >> 4)
				last_sum = this_sum
				this_sum = next_sum
			}
			if last * 2 < width {
				row[last * 2] = u8((this_sum * 3 + last_sum + 8) >> 4)
			}
			if last * 2 + 1 < width {
				row[last * 2 + 1] = u8((this_sum * 4 + 7) >> 4)
			}
		}
		.replicate {
			ratio_h := d.max_h / c.h
			at := (y / (d.max_v / c.v)) * c.stride
			for x in 0..width {
				row[x] = plane[at + x / ratio_h]
			}
		}
		.nearest {
			at := (y * c.v / d.max_v) * c.stride
			for x in 0..width {
				row[x] = plane[at + x * c.h / d.max_h]
			}
		}
	}
}

// near_row returns the row nearest to output row `y` after component row `near`, within `height` rows.
@[inline]
fn near_row(near int, y int, height int) int {
	if y & 1 == 0 {
		return if near > 0 { near - 1 } else { 0 }
	}
	return if near + 1 < height { near + 1 } else { height - 1 }
}

fn (d &Decoder) color_transform() ColorTransform {
	if d.comp_count == 1 {
		return .gray
	}
	if d.comp_count == 4 {
		return if d.has_adobe && d.adobe_transform == 2 { .ycck } else { .cmyk }
	}
	if d.has_jfif {
		return .ycc
	}
	if d.has_adobe {
		return if d.adobe_transform == 0 { .rgb } else { .ycc }
	}
	if d.comps[0].id == `R` && d.comps[1].id == `G` && d.comps[2].id == `B` {
		return .rgb
	}
	return .ycc
}

struct YccTables {
	cr_r [256]int
	cb_b [256]int
	cr_g [256]int
	cb_g [256]int
}

// make_ycc_tables returns the YCbCr to RGB tables of libjpeg (`jdcolor.c`), 16 bit fixed point.
fn make_ycc_tables() YccTables {
	t := YccTables{}
	half :: 1 << 15
	for i in 0..256 {
		x := i - 128
		t.cr_r[i] = (91881 * x + half) >> 16
		t.cb_b[i] = (116130 * x + half) >> 16
		t.cr_g[i] = -46802 * x
		t.cb_g[i] = -22554 * x + half
	}
	return t
}

// mul_div255 returns `a * b / 255` rounded, like Pillow.
@[inline]
fn mul_div255(a int, b int) int {
	value := a * b + 128
	return ((value >> 8) + value) >> 8
}

fn (d &Decoder) write_pixels(out &image.Image) {
	d.make_planes()
	transform := d.color_transform()
	tables := make_ycc_tables()
	width := d.width
	rows := [][]u8{len: d.comp_count, @allocator: d.alloc}
	for i in 0..d.comp_count {
		rows[i] = []u8{len: width + 1, @allocator: d.alloc}
	}
	defer {
		for i in 0..d.comp_count {
			rows[i].free()
		}
		rows.free()
	}
	pixels := out.pixels
	for y in 0..d.height {
		for i in 0..d.comp_count {
			d.upsample_row(&d.comps[i], y, &rows[i])
		}
		at := y * width * 4
		row0 := rows[0]
		match transform {
			.gray {
				for x in 0..width {
					value := row0[x]
					pixels[at] = value
					pixels[at + 1] = value
					pixels[at + 2] = value
					pixels[at + 3] = 255
					at += 4
				}
			}
			.rgb {
				row1 := rows[1]
				row2 := rows[2]
				for x in 0..width {
					pixels[at] = row0[x]
					pixels[at + 1] = row1[x]
					pixels[at + 2] = row2[x]
					pixels[at + 3] = 255
					at += 4
				}
			}
			.ycc {
				row1 := rows[1]
				row2 := rows[2]
				for x in 0..width {
					luma := int(row0[x])
					cb := int(row1[x])
					cr := int(row2[x])
					pixels[at] = clamp_u8(luma + tables.cr_r[cr])
					pixels[at + 1] = clamp_u8(luma + ((tables.cb_g[cb] + tables.cr_g[cr]) >> 16))
					pixels[at + 2] = clamp_u8(luma + tables.cb_b[cb])
					pixels[at + 3] = 255
					at += 4
				}
			}
			.cmyk, .ycck {
				row1 := rows[1]
				row2 := rows[2]
				row3 := rows[3]
				for x in 0..width {
					cyan := int(row0[x])
					magenta := int(row1[x])
					yellow := int(row2[x])
					if transform == .ycck {
						luma := cyan
						cb := magenta
						cr := yellow
						cyan = 255 - int(clamp_u8(luma + tables.cr_r[cr]))
						magenta = 255 - int(clamp_u8(luma + ((tables.cb_g[cb] + tables.cr_g[cr]) >> 16)))
						yellow = 255 - int(clamp_u8(luma + tables.cb_b[cb]))
					}
					// CMYK samples are inverted, like Adobe writes them
					white := int(row3[x])
					pixels[at] = clamp_u8(white - mul_div255(255 - cyan, white))
					pixels[at + 1] = clamp_u8(white - mul_div255(255 - magenta, white))
					pixels[at + 2] = clamp_u8(white - mul_div255(255 - yellow, white))
					pixels[at + 3] = 255
					at += 4
				}
			}
		}
	}
}
