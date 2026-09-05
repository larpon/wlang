// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import encoding.binary

c_font_max_points :: 4096 // max point count of one glyph

c_font_bezier_steps :: 6

c_font_max_composite_depth :: 8 // max nesting depth of composite glyphs

// TrueType glyph point flags
c_font_flag_on_curve :: u8(1)
c_font_flag_x_is_byte :: u8(2)
c_font_flag_y_is_byte :: u8(4)
c_font_flag_repeat :: u8(8)
c_font_flag_x_is_same_or_positive :: u8(16)
c_font_flag_y_is_same_or_positive :: u8(32)

// TrueType composite glyph component flags
c_font_component_args_are_words :: 1
c_font_component_args_are_xy_values :: 2
c_font_component_has_scale :: 8
c_font_component_has_more :: 32
c_font_component_has_xy_scale :: 64
c_font_component_has_2x2_matrix :: 128

struct FontEdge {
	x0 f32
	y0 f32
	x1 f32
	y1 f32
}

struct Outline {
	edges    []FontEdge
	min_x    int
	min_y    int
	max_x    int
	max_y    int
	is_empty bool
}

// glyph_outline returns the contours of glyph `glyph_id`.
fn (f &Font) glyph_outline(glyph_id int, a mem.Allocator) !Outline {
	outline := Outline{
		edges:    []FontEdge{@allocator: a}
		is_empty: true
	}
	f.append_glyph_edges(glyph_id, 0.0, 0.0, &outline, 0)!
	return outline
}

struct GlyphByteRange {
	start int
	end   int
}

// glyph_byte_range returns the byte range of glyph `glyph_id` inside `glyf` table.
fn (f &Font) glyph_byte_range(glyph_id int) !GlyphByteRange {
	if glyph_id < 0 || glyph_id >= f.num_glyphs {
		return error('font: glyph id ${glyph_id} out of range')
	}
	if f.glyph_offset_format == .long {
		return GlyphByteRange{
			start: int(binary.read_be_u32(f.data, f.loca_offset + (glyph_id * 4)))
			end:   int(binary.read_be_u32(f.data, f.loca_offset + ((glyph_id + 1) * 4)))
		}
	}
	// short `loca` entries store the offset divided by 2
	return GlyphByteRange{
		start: int(binary.read_be_u16(f.data, f.loca_offset + (glyph_id * 2))) * 2
		end:   int(binary.read_be_u16(f.data, f.loca_offset + ((glyph_id + 1) * 2))) * 2
	}
}

struct GlyphHeader {
	num_contours int // NOTE: negative for composite glyphs
	min_x        int
	min_y        int
	max_x        int
	max_y        int
}

c_glyph_header_size :: 10 // size in bytes of `GlyphHeader`

fn (f &Font) glyph_header(at int) !GlyphHeader {
	if at < 0 || at + c_glyph_header_size > f.data.len {
		return error('font: truncated glyph header')
	}
	return GlyphHeader{
		num_contours: font_i16(f.data, at)
		min_x:        font_i16(f.data, at + 2)
		min_y:        font_i16(f.data, at + 4)
		max_x:        font_i16(f.data, at + 6)
		max_y:        font_i16(f.data, at + 8)
	}
}

struct GlyphComponent {
	flags    int // `c_font_component_*` bits
	glyph_id int
	arg1     int // x offset, or a point number without `c_font_component_args_are_xy_values`
	arg2     int // y offset, or a point number
	size     int // bytes of the component in the glyph data
}

fn (f &Font) glyph_component(at int) !GlyphComponent {
	if at < 0 || at + 4 > f.data.len {
		return error('font: truncated composite glyph')
	}
	flags :: int(binary.read_be_u16(f.data, at))
	args_size :: if (flags & c_font_component_args_are_words) != 0 { 4 } else { 2 }
	transform_size := 0
	if (flags & c_font_component_has_scale) != 0 {
		transform_size = 2
	} else if (flags & c_font_component_has_xy_scale) != 0 {
		transform_size = 4
	} else if (flags & c_font_component_has_2x2_matrix) != 0 {
		transform_size = 8
	}
	size :: 4 + args_size + transform_size
	if at + size > f.data.len {
		return error('font: truncated composite glyph')
	}
	component := GlyphComponent{
		flags:    flags
		glyph_id: int(binary.read_be_u16(f.data, at + 2))
		size:     size
	}
	if args_size == 4 {
		component.arg1 = font_i16(f.data, at + 4)
		component.arg2 = font_i16(f.data, at + 6)
	} else {
		component.arg1 = font_i8(f.data, at + 4)
		component.arg2 = font_i8(f.data, at + 5)
	}
	return component
}

fn (f &Font) append_glyph_edges(glyph_id int, dx f32, dy f32, outline &Outline, depth int) ! {
	if depth > c_font_max_composite_depth {
		return error('font: composite glyph nesting too deep')
	}
	byte_range :: f.glyph_byte_range(glyph_id)!
	if byte_range.end <= byte_range.start {
		return // empty glyph (e.g. space)
	}
	header :: f.glyph_header(f.glyf_offset + byte_range.start)!
	if outline.is_empty {
		outline.min_x = header.min_x
		outline.min_y = header.min_y
		outline.max_x = header.max_x
		outline.max_y = header.max_y
		outline.is_empty = false
	} else {
		if header.min_x < outline.min_x {
			outline.min_x = header.min_x
		}
		if header.min_y < outline.min_y {
			outline.min_y = header.min_y
		}
		if header.max_x > outline.max_x {
			outline.max_x = header.max_x
		}
		if header.max_y > outline.max_y {
			outline.max_y = header.max_y
		}
	}
	glyph_body :: f.glyf_offset + byte_range.start + c_glyph_header_size
	if header.num_contours < 0 {
		f.append_composite_edges(glyph_body, dx, dy, outline, depth)!
		return
	}
	f.append_simple_edges(glyph_body, header.num_contours, dx, dy, outline)!
}

fn (f &Font) append_simple_edges(start_pos int, num_contours int, dx f32, dy f32, outline &Outline) ! {
	data :: f.data
	pos := start_pos
	contour_end_points := []int{@allocator: f.allocator}
	defer {
		contour_end_points.free()
	}
	last_point := -1
	for contour := 0; contour < num_contours; contour++ {
		end_point :: int(binary.read_be_u16(data, pos))
		contour_end_points << end_point
		if end_point > last_point {
			last_point = end_point
		}
		pos += 2
	}
	point_count :: last_point + 1
	if point_count <= 0 || point_count > c_font_max_points {
		return
	}
	instructions_len :: int(binary.read_be_u16(data, pos))
	pos += 2 + instructions_len
	flags := []u8{len: point_count, @allocator: f.allocator}
	defer {
		flags.free()
	}
	point := 0
	for point < point_count {
		flag :: data[pos]
		pos++
		flags[point] = flag
		point++
		if (flag & c_font_flag_repeat) != u8(0) {
			repeat_count :: int(data[pos])
			pos++
			for r := 0; r < repeat_count && point < point_count; r++ {
				flags[point] = flag
				point++
			}
		}
	}
	// coordinates are deltas to previous point(s), byte with sign flag or `i16`
	xs := []int{len: point_count, @allocator: f.allocator}
	defer {
		xs.free()
	}
	x := 0
	for k := 0; k < point_count; k++ {
		flag :: flags[k]
		if (flag & c_font_flag_x_is_byte) != u8(0) {
			delta :: int(data[pos])
			pos++
			if (flag & c_font_flag_x_is_same_or_positive) != u8(0) {
				x += delta
			} else {
				x -= delta
			}
		} else if (flag & c_font_flag_x_is_same_or_positive) == u8(0) {
			x += font_i16(data, pos)
			pos += 2
		}
		xs[k] = x
	}
	ys := []int{len: point_count, @allocator: f.allocator}
	defer {
		ys.free()
	}
	y := 0
	for k := 0; k < point_count; k++ {
		flag :: flags[k]
		if (flag & c_font_flag_y_is_byte) != u8(0) {
			delta :: int(data[pos])
			pos++
			if (flag & c_font_flag_y_is_same_or_positive) != u8(0) {
				y += delta
			} else {
				y -= delta
			}
		} else if (flag & c_font_flag_y_is_same_or_positive) == u8(0) {
			y += font_i16(data, pos)
			pos += 2
		}
		ys[k] = y
	}
	first_point := 0
	for contour := 0; contour < num_contours; contour++ {
		end_point :: contour_end_points[contour]
		font_flatten_contour(outline, flags, xs, ys, first_point, end_point, dx, dy)
		first_point = end_point + 1
	}
}

fn (f &Font) append_composite_edges(start_pos int, dx f32, dy f32, outline &Outline, depth int) ! {
	pos := start_pos
	for {
		component :: f.glyph_component(pos)!
		pos += component.size
		component_dx := dx
		component_dy := dy
		// not supported
		if (component.flags & c_font_component_args_are_xy_values) != 0 {
			component_dx += f32(component.arg1)
			component_dy += f32(component.arg2)
		}
		f.append_glyph_edges(component.glyph_id, component_dx, component_dy, outline, depth + 1)!
		if (component.flags & c_font_component_has_more) == 0 {
			break
		}
	}
}

fn font_flatten_contour(outline &Outline, flags []u8, xs []int, ys []int, first int, last int, dx f32, dy f32) {
	count :: last - first + 1
	if count < 2 {
		return
	}
	start_x := f32(0.0)
	start_y := f32(0.0)
	first_on_curve := -1
	for k := first; k <= last; k++ {
		if (flags[k] & c_font_flag_on_curve) != u8(0) {
			first_on_curve = k
			break
		}
	}
	if first_on_curve < 0 {
		// points are off-curve
		start_x = (f32(xs[first]) + f32(xs[last])) / 2.0
		start_y = (f32(ys[first]) + f32(ys[last])) / 2.0
	} else {
		start_x = f32(xs[first_on_curve])
		start_y = f32(ys[first_on_curve])
	}
	current_x := start_x
	current_y := start_y
	walk_begin :: if first_on_curve < 0 { first } else { first_on_curve + 1 }
	has_control_point := false
	control_x := f32(0.0)
	control_y := f32(0.0)
	for step := 0; step < count; step++ {
		k :: first + ((walk_begin - first + step) % count)
		is_on_curve :: (flags[k] & c_font_flag_on_curve) != u8(0)
		point_x :: f32(xs[k])
		point_y :: f32(ys[k])
		if is_on_curve {
			if has_control_point {
				font_flatten_quad(outline, current_x, current_y, control_x, control_y, point_x, point_y, dx, dy)
				has_control_point = false
			} else {
				outline.edges << FontEdge{
					x0: current_x + dx
					y0: current_y + dy
					x1: point_x + dx
					y1: point_y + dy
				}
			}
			current_x = point_x
			current_y = point_y
		} else {
			if has_control_point {
				// two off-curve points in a row
				mid_x :: (control_x + point_x) / 2.0
				mid_y :: (control_y + point_y) / 2.0
				font_flatten_quad(outline, current_x, current_y, control_x, control_y, mid_x, mid_y, dx, dy)
				current_x = mid_x
				current_y = mid_y
			}
			control_x = point_x
			control_y = point_y
			has_control_point = true
		}
	}
	if has_control_point {
		font_flatten_quad(outline, current_x, current_y, control_x, control_y, start_x, start_y, dx, dy)
	} else {
		outline.edges << FontEdge{
			x0: current_x + dx
			y0: current_y + dy
			x1: start_x + dx
			y1: start_y + dy
		}
	}
}

fn font_flatten_quad(outline &Outline, x0 f32, y0 f32, control_x f32, control_y f32, x1 f32, y1 f32, dx f32, dy f32) {
	previous_x := x0
	previous_y := y0
	for i := 1; i <= c_font_bezier_steps; i++ {
		t :: f32(i) / f32(c_font_bezier_steps)
		one_minus_t :: 1.0 - t
		start_weight :: one_minus_t * one_minus_t
		control_weight :: 2.0 * one_minus_t * t
		end_weight :: t * t
		next_x :: (start_weight * x0) + (control_weight * control_x) + (end_weight * x1)
		next_y :: (start_weight * y0) + (control_weight * control_y) + (end_weight * y1)
		outline.edges << FontEdge{
			x0: previous_x + dx
			y0: previous_y + dy
			x1: next_x + dx
			y1: next_y + dy
		}
		previous_x = next_x
		previous_y = next_y
	}
}

fn font_i8(bytes []u8, offset int) int {
	value :: int(bytes[offset])
	if value >= 128 {
		return value - 256
	}
	return value
}
