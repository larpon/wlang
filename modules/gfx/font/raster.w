// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

c_font_scanlines_per_row :: 4 // vertical supersampling factor

c_font_max_bitmap_size :: 8192

// rasterize renders (unicode) `codepoint` at a `px` pixel em size to a `Glyph`.
pub fn (f &Font) rasterize(codepoint int, px f32, a mem.Allocator) !Glyph {
	glyph_id :: f.glyph_index(codepoint)
	return f.rasterize_glyph(glyph_id, px, a)!
}

// rasterize_glyph renders glyph `glyph_id` at a `px` pixel em size into a `Glyph`.
pub fn (f &Font) rasterize_glyph(glyph_id int, px f32, a mem.Allocator) !Glyph {
	alloc :: __pick_allocator(a, context.@allocator)
	scale :: f.scale_for_pixels(px)
	advance :: f32(f.glyph_advance_units(glyph_id)) * scale
	outline := f.glyph_outline(glyph_id, alloc)!
	if outline.is_empty || outline.edges.len == 0 {
		outline.edges.free()
		return Glyph{
			w:         0
			h:         0
			alpha:     []u8{@allocator: alloc}
			advance:   advance
			allocator: alloc
		}
	}
	// font units are y up and the bitmap is y down... confusing
	bitmap_left :: font_floor_i(f32(outline.min_x) * scale) - 1
	bitmap_bottom :: font_floor_i(f32(outline.min_y) * scale) - 1
	bitmap_right :: font_ceil_i(f32(outline.max_x) * scale) + 1
	bitmap_top :: font_ceil_i(f32(outline.max_y) * scale) + 1
	width :: bitmap_right - bitmap_left
	height :: bitmap_top - bitmap_bottom
	if width <= 0 || height <= 0 || width > c_font_max_bitmap_size || height > c_font_max_bitmap_size {
		outline.edges.free()
		return Glyph{
			alpha:     []u8{@allocator: alloc}
			advance:   advance
			allocator: alloc
		}
	}
	alpha := []u8{len: width * height, @allocator: alloc}
	bitmap_edges := []FontEdge{cap: outline.edges.len, @allocator: alloc}
	for i := 0; i < outline.edges.len; i++ {
		edge :: outline.edges[i]
		bitmap_edges << FontEdge{
			x0: (edge.x0 * scale) - f32(bitmap_left)
			y0: f32(bitmap_top) - (edge.y0 * scale)
			x1: (edge.x1 * scale) - f32(bitmap_left)
			y1: f32(bitmap_top) - (edge.y1 * scale)
		}
	}
	outline.edges.free()
	row_alpha := []f32{len: width, @allocator: alloc}
	crossings := []FontCrossing{len: bitmap_edges.len, @allocator: alloc}
	// edge antialiasing
	for row := 0; row < height; row++ {
		for column := 0; column < width; column++ {
			row_alpha[column] = 0.0
		}
		for scanline := 0; scanline < c_font_scanlines_per_row; scanline++ {
			scan_y :: f32(row) + ((f32(scanline) + 0.5) / f32(c_font_scanlines_per_row))
			font_scan_row(bitmap_edges, scan_y, width, &row_alpha, &crossings)
		}
		scanline_weight :: 1.0 / f32(c_font_scanlines_per_row)
		row_start :: row * width
		for column := 0; column < width; column++ {
			pixel_alpha := row_alpha[column] * scanline_weight
			if pixel_alpha < 0.0 {
				pixel_alpha = 0.0
			}
			if pixel_alpha > 1.0 {
				pixel_alpha = 1.0
			}
			alpha[row_start + column] = u8(pixel_alpha * 255.0)
		}
	}
	bitmap_edges.free()
	row_alpha.free()
	crossings.free()
	return Glyph{
		w:         width
		h:         height
		alpha:     alpha
		left:      bitmap_left
		top:       bitmap_top
		advance:   advance
		allocator: alloc
	}
}

// alpha_at returns alpha value at (`x`, `y`), or `0` if x,y is outside bitmap.
pub fn (g &Glyph) alpha_at(x int, y int) u8 {
	if x < 0 || y < 0 || x >= g.w || y >= g.h {
		return 0
	}
	return g.alpha[(y * g.w) + x]
}

struct FontCrossing {
	x         f32
	direction int
}

// font_scan_row adds alpha of scanline `scan_y` to `row_alpha`.
fn font_scan_row(edges []FontEdge, scan_y f32, width int, row_alpha &[]f32, crossings &[]FontCrossing) {
	crossing_count := 0
	for i := 0; i < edges.len; i++ {
		edge :: edges[i]
		top_y := edge.y0
		bottom_y := edge.y1
		top_x := edge.x0
		bottom_x := edge.x1
		if top_y == bottom_y {
			continue
		}
		direction := 1
		if top_y > bottom_y {
			swap_y :: top_y
			top_y = bottom_y
			bottom_y = swap_y
			swap_x :: top_x
			top_x = bottom_x
			bottom_x = swap_x
			direction = -1
		}
		if scan_y < top_y || scan_y >= bottom_y {
			continue
		}
		crossings[crossing_count] = FontCrossing{
			x:         top_x + ((bottom_x - top_x) * ((scan_y - top_y) / (bottom_y - top_y)))
			direction: direction
		}
		crossing_count++
	}
	if crossing_count < 2 {
		return
	}
	// insertion sort by x, glyphs have few edges per scanline
	for i := 1; i < crossing_count; i++ {
		key :: crossings[i]
		j := i - 1
		for j >= 0 && crossings[j].x > key.x {
			crossings[j + 1] = crossings[j]
			j--
		}
		crossings[j + 1] = key
	}
	// spans with a non-zero winding are inside, `font_span_alpha` weights their partial edge pixels
	winding := 0
	for i := 0; i < crossing_count - 1; i++ {
		winding += crossings[i].direction
		if winding == 0 {
			continue
		}
		font_span_alpha(row_alpha, width, crossings[i].x, crossings[i + 1].x)
	}
}

// font_span_alpha adds alpha over [`span_left`, `span_right`) to `row_alpha`.
fn font_span_alpha(row_alpha &[]f32, width int, span_left f32, span_right f32) {
	// weights are two boundary pixel by their *partial* horizontal overlap
	left := span_left
	right := span_right
	if right <= 0.0 || left >= f32(width) {
		return
	}
	if left < 0.0 {
		left = 0.0
	}
	if right > f32(width) {
		right = f32(width)
	}
	left_pixel :: font_floor_i(left)
	right_pixel :: font_floor_i(right)
	if left_pixel == right_pixel {
		if left_pixel >= 0 && left_pixel < width {
			row_alpha[left_pixel] += right - left
		}
		return
	}
	if left_pixel >= 0 && left_pixel < width {
		row_alpha[left_pixel] += f32(left_pixel + 1) - left
	}
	for column := left_pixel + 1; column < right_pixel; column++ {
		if column >= 0 && column < width {
			row_alpha[column] += 1.0
		}
	}
	if right_pixel >= 0 && right_pixel < width {
		row_alpha[right_pixel] += right - f32(right_pixel)
	}
}

fn font_floor_i(value f32) int {
	whole := int(value)
	if value < 0.0 && f32(whole) != value {
		whole--
	}
	return whole
}

fn font_ceil_i(value f32) int {
	whole := int(value)
	if value > 0.0 && f32(whole) != value {
		whole++
	}
	return whole
}
