// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import math
$import mem

c_geometry_2d_vertex_floats :: 6 // x, y, r, g, b, a
c_geometry_2d_max_inverse_length2 :: f32(100.0) // limits the miter offset of very sharp triangle corners

// Geometry2D contains pixel space x,y,r,g,b,a vertices in the draw color, alpha scaled per vertex.
struct Geometry2D {
	vertices []f32
	red      f32
	green    f32
	blue     f32
	alpha    f32
}

// make_geometry_2d returns an empty `Geometry2D` in current draw color with capacity for `vertex_count` vertices.
fn (c &Context) make_geometry_2d(vertex_count int, allocator mem.Allocator) Geometry2D {
	color :: c.state.color
	return Geometry2D{
		vertices: []f32{cap: vertex_count * c_geometry_2d_vertex_floats, @allocator: allocator}
		red:      f32(color.r) / 255.0
		green:    f32(color.g) / 255.0
		blue:     f32(color.b) / 255.0
		alpha:    f32(color.a) / 255.0
	}
}

// add_vertex adds the vertex at (`x`, `y`) with `alpha_scale` times the draw color alpha.
fn (g &Geometry2D) add_vertex(x f32, y f32, alpha_scale f32) {
	g.vertices << x
	g.vertices << y
	g.vertices << g.red
	g.vertices << g.green
	g.vertices << g.blue
	g.vertices << (g.alpha * alpha_scale)
}

fn (g &Geometry2D) add_rect(x int, y int, width int, height int) {
	if width <= 0 || height <= 0 {
		return
	}
	x0 :: f32(x)
	y0 :: f32(y)
	x1 :: f32(x + width)
	y1 :: f32(y + height)
	g.add_vertex(x0, y0, 1.0)
	g.add_vertex(x1, y0, 1.0)
	g.add_vertex(x1, y1, 1.0)
	g.add_vertex(x0, y0, 1.0)
	g.add_vertex(x1, y1, 1.0)
	g.add_vertex(x0, y1, 1.0)
}

fn (g &Geometry2D) add_quad(x0 f32, y0 f32, alpha_scale0 f32, x1 f32, y1 f32, alpha_scale1 f32, x2 f32, y2 f32, alpha_scale2 f32, x3 f32, y3 f32, alpha_scale3 f32) {
	g.add_vertex(x0, y0, alpha_scale0)
	g.add_vertex(x1, y1, alpha_scale1)
	g.add_vertex(x2, y2, alpha_scale2)
	g.add_vertex(x0, y0, alpha_scale0)
	g.add_vertex(x2, y2, alpha_scale2)
	g.add_vertex(x3, y3, alpha_scale3)
}

// draw_geometry_2d draws all vertices of `geometry` as `topology` and frees them.
fn (c &Context) draw_geometry_2d(topology PrimitiveType, geometry &Geometry2D) {
	vertex_count :: geometry.vertices.len / c_geometry_2d_vertex_floats
	if vertex_count > 0 {
		c.backend_draw_geometry(topology, geometry.vertices, vertex_count)
	}
	geometry.vertices.free()
}

fn (c &Context) backend_draw_point(x int, y int) {
	geometry := c.make_geometry_2d(1, c.allocator)
	geometry.add_vertex(f32(x) + 0.5, f32(y) + 0.5, 1.0)
	c.draw_geometry_2d(.points, &geometry)
}

// backend_draw_line draws the pixels of the Bresenham line, endpoints included, or a Wu style alpha blended line with `set_aa(true)`.
fn (c &Context) backend_draw_line(x0 int, y0 int, x1 int, y1 int) {
	if c.state.aa && !(x0 == x1 || y0 == y1) {
		c.geometry_2d_draw_line_aa(x0, y0, x1, y1)
		return
	}
	dx :: geometry_2d_abs(x1 - x0)
	dy :: -geometry_2d_abs(y1 - y0)
	geometry := c.make_geometry_2d((dx - dy + 1) * 6, c.allocator)
	step_x := 1
	if x0 >= x1 {
		step_x = -1
	}
	step_y := 1
	if y0 >= y1 {
		step_y = -1
	}
	step_error := dx + dy
	x := x0
	y := y0
	// pixels in row or column merge into rectangle
	run_x0 := x0
	run_y0 := y0
	run_x1 := x0
	run_y1 := y0
	for {
		if x == x1 && y == y1 {
			break
		}
		doubled_error :: 2 * step_error
		if doubled_error >= dy {
			step_error += dy
			x += step_x
		}
		if doubled_error <= dx {
			step_error += dx
			y += step_y
		}
		is_single_pixel :: run_x0 == run_x1 && run_y0 == run_y1
		if y == run_y0 && y == run_y1 && (is_single_pixel || run_x0 != run_x1) {
			run_x0 = geometry_2d_min(run_x0, x)
			run_x1 = geometry_2d_max(run_x1, x)
			continue
		}
		if x == run_x0 && x == run_x1 && (is_single_pixel || run_y0 != run_y1) {
			run_y0 = geometry_2d_min(run_y0, y)
			run_y1 = geometry_2d_max(run_y1, y)
			continue
		}
		geometry.add_rect(run_x0, run_y0, (run_x1 - run_x0) + 1, (run_y1 - run_y0) + 1)
		run_x0 = x
		run_y0 = y
		run_x1 = x
		run_y1 = y
	}
	geometry.add_rect(run_x0, run_y0, (run_x1 - run_x0) + 1, (run_y1 - run_y0) + 1)
	c.draw_geometry_2d(.triangles, &geometry)
}

// geometry_2d_draw_line_aa draws an anitaliased line.
fn (c &Context) geometry_2d_draw_line_aa(x0 int, y0 int, x1 int, y1 int) {
	dx :: f32(x1 - x0)
	dy :: f32(y1 - y0)
	is_steep :: geometry_2d_abs(y1 - y0) > geometry_2d_abs(x1 - x0)

	extend := f32(0.5) / geometry_2d_absf(dx)
	minor_x := f32(0.0)
	minor_y := f32(1.0)
	if is_steep {
		extend = f32(0.5) / geometry_2d_absf(dy)
		minor_x = 1.0
		minor_y = 0.0
	}
	start_x :: (f32(x0) + 0.5) - (dx * extend)
	start_y :: (f32(y0) + 0.5) - (dy * extend)
	end_x :: (f32(x1) + 0.5) + (dx * extend)
	end_y :: (f32(y1) + 0.5) + (dy * extend)
	geometry := c.make_geometry_2d(12, c.allocator)
	geometry.add_quad(start_x - minor_x, start_y - minor_y, 0.0, end_x - minor_x, end_y - minor_y, 0.0, end_x, end_y, 1.0, start_x, start_y, 1.0)
	geometry.add_quad(start_x, start_y, 1.0, end_x, end_y, 1.0, end_x + minor_x, end_y + minor_y, 0.0, start_x + minor_x, start_y + minor_y, 0.0)
	c.draw_geometry_2d(.triangles, &geometry)
}

fn (c &Context) backend_draw_rect(x int, y int, width int, height int) {
	geometry := c.make_geometry_2d(24, c.allocator)
	geometry.add_rect(x, y, width, 1)
	geometry.add_rect(x, y + height - 1, width, 1)
	geometry.add_rect(x, y + 1, 1, height - 2)
	geometry.add_rect(x + width - 1, y + 1, 1, height - 2)
	c.draw_geometry_2d(.triangles, &geometry)
}

fn (c &Context) backend_fill_rect(x int, y int, width int, height int) {
	geometry := c.make_geometry_2d(6, c.allocator)
	geometry.add_rect(x, y, width, height)
	c.draw_geometry_2d(.triangles, &geometry)
}

fn (c &Context) backend_fill_triangle(x0 int, y0 int, x1 int, y1 int, x2 int, y2 int) {
	if c.state.aa {
		c.geometry_2d_fill_triangle_aa(x0, y0, x1, y1, x2, y2)
		return
	}
	area :: ((x1 - x0) * (y2 - y0)) - ((y1 - y0) * (x2 - x0))
	if area == 0 {
		return
	}
	winding_sign := 1
	if area < 0 {
		winding_sign = -1
	}
	target :: c.image_slot(c.pass_target) or { return }
	first_y :: geometry_2d_max(geometry_2d_min(y0, geometry_2d_min(y1, y2)), 0)
	last_y :: geometry_2d_min(geometry_2d_max(y0, geometry_2d_max(y1, y2)), target.desc.height - 1)
	row_span :: PixelSpan{
		first_x: geometry_2d_max(geometry_2d_min(x0, geometry_2d_min(x1, x2)), 0)
		last_x:  geometry_2d_min(geometry_2d_max(x0, geometry_2d_max(x1, x2)), target.desc.width - 1)
	}
	geometry := c.make_geometry_2d(6, c.allocator)

	run_span := PixelSpan{
		first_x: 0
		last_x:  -1
	}
	run_y := first_y
	for y := first_y; y <= last_y; y++ {
		span := geometry_2d_edge_span(row_span, x1, y1, x2, y2, y, winding_sign)
		span = geometry_2d_edge_span(span, x2, y2, x0, y0, y, winding_sign)
		span = geometry_2d_edge_span(span, x0, y0, x1, y1, y, winding_sign)
		if span.first_x > span.last_x {
			span = PixelSpan{
				first_x: 0
				last_x:  -1
			}
		}
		if span != run_span {
			geometry.add_rect(run_span.first_x, run_y, (run_span.last_x - run_span.first_x) + 1, y - run_y)
			run_span = span
			run_y = y
		}
	}
	geometry.add_rect(run_span.first_x, run_y, (run_span.last_x - run_span.first_x) + 1, (last_y + 1) - run_y)
	c.draw_geometry_2d(.triangles, &geometry)
}

struct PixelSpan {
	first_x int
	last_x  int
}

fn geometry_2d_edge_span(span PixelSpan, ax int, ay int, bx int, by int, y int, winding_sign int) PixelSpan {
	// edge function is `offset - slope * (x - ax)`
	offset :: winding_sign * ((bx - ax) * (y - ay))
	slope :: winding_sign * (by - ay)
	result := span
	if slope > 0 {
		result.last_x = geometry_2d_min(result.last_x, ax + geometry_2d_floor_div(offset, slope))
	} else if slope < 0 {
		result.first_x = geometry_2d_max(result.first_x, ax - geometry_2d_floor_div(offset, -slope))
	} else if offset < 0 {
		result.last_x = result.first_x - 1
	}
	return result
}

fn geometry_2d_floor_div(dividend int, divisor int) int {
	quotient := dividend / divisor
	if dividend % divisor != 0 && dividend < 0 {
		quotient--
	}
	return quotient
}

fn (c &Context) geometry_2d_fill_triangle_aa(x0 int, y0 int, x1 int, y1 int, x2 int, y2 int) {
	xs := [3]f32{}
	ys := [3]f32{}
	xs[0] = f32(x0)
	ys[0] = f32(y0)
	xs[1] = f32(x1)
	ys[1] = f32(y1)
	xs[2] = f32(x2)
	ys[2] = f32(y2)
	area :: ((xs[1] - xs[0]) * (ys[2] - ys[0])) - ((ys[1] - ys[0]) * (xs[2] - xs[0]))
	if area == 0.0 {
		return
	}

	normal_xs := [3]f32{}
	normal_ys := [3]f32{}
	for i := 0; i < 3; i++ {
		next :: (i + 1) % 3
		edge_x :: xs[next] - xs[i]
		edge_y :: ys[next] - ys[i]
		// TODO: this is a bit expensive...
		inverse_length := f32(1.0) / f32(math.sqrt(f64((edge_x * edge_x) + (edge_y * edge_y))))
		if area > 0.0 {
			inverse_length = -inverse_length
		}
		normal_xs[i] = -edge_y * inverse_length
		normal_ys[i] = edge_x * inverse_length
	}
	inner_xs := [3]f32{}
	inner_ys := [3]f32{}
	outer_xs := [3]f32{}
	outer_ys := [3]f32{}
	for i := 0; i < 3; i++ {
		previous :: (i + 2) % 3
		miter_x := (normal_xs[previous] + normal_xs[i]) * 0.5
		miter_y := (normal_ys[previous] + normal_ys[i]) * 0.5
		length2 :: (miter_x * miter_x) + (miter_y * miter_y)
		inverse_length2 := c_geometry_2d_max_inverse_length2
		if length2 * c_geometry_2d_max_inverse_length2 > 1.0 {
			inverse_length2 = f32(1.0) / length2
		}
		miter_x *= inverse_length2 * 0.5
		miter_y *= inverse_length2 * 0.5
		inner_xs[i] = xs[i] - miter_x
		inner_ys[i] = ys[i] - miter_y
		outer_xs[i] = xs[i] + miter_x
		outer_ys[i] = ys[i] + miter_y
	}
	geometry := c.make_geometry_2d(21, c.allocator)
	for i := 0; i < 3; i++ {
		geometry.add_vertex(inner_xs[i], inner_ys[i], 1.0)
	}
	for i := 0; i < 3; i++ {
		next :: (i + 1) % 3
		geometry.add_quad(inner_xs[i], inner_ys[i], 1.0, inner_xs[next], inner_ys[next], 1.0, outer_xs[next], outer_ys[next], 0.0, outer_xs[i], outer_ys[i], 0.0)
	}
	c.draw_geometry_2d(.triangles, &geometry)
}

fn geometry_2d_min(a int, b int) int {
	if a < b {
		return a
	}
	return b
}

fn geometry_2d_max(a int, b int) int {
	if a > b {
		return a
	}
	return b
}

fn geometry_2d_abs(value int) int {
	if value < 0 {
		return -value
	}
	return value
}

fn geometry_2d_absf(value f32) f32 {
	if value < 0.0 {
		return -value
	}
	return value
}
