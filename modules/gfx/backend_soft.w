// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import math

fn backend_kind() Backend {
	return .soft
}

fn (c &Context) backend_setup() ! {}

fn (c &Context) backend_shutdown() {}

fn (c &Context) backend_make_image(slot &ImageSlot) ! {
	pixel_bytes :: u64(slot.desc.width) * u64(slot.desc.height) * u64(4)
	sample_count :: u64(slot.desc.sample_count)
	pixels :: &u8(c.allocator.alloc(pixel_bytes))
	if pixels == nil {
		return error('gfx: soft backend image allocation of ${pixel_bytes} bytes failed'@error)
	}
	mem.memset(pixels, 0, isize(pixel_bytes))
	slot.pixels = pixels
	if slot.desc.usage == .render_target {
		depth :: &f32(c.allocator.alloc(pixel_bytes * sample_count))
		if depth == nil {
			c.backend_discard_image(slot)
			return error('gfx: soft backend depth allocation of ${pixel_bytes * sample_count} bytes failed'@error)
		}
		slot.depth = depth
		if slot.desc.sample_count > 1 {
			samples :: &u8(c.allocator.alloc(pixel_bytes * sample_count))
			if samples == nil {
				c.backend_discard_image(slot)
				return error('gfx: soft backend sample allocation of ${pixel_bytes * sample_count} bytes failed'@error)
			}
			mem.memset(samples, 0, isize(pixel_bytes * sample_count))
			slot.samples = samples
		}
	}
}

fn (c &Context) backend_discard_image(slot &ImageSlot) {
	if slot.pixels != nil {
		c.allocator.free(slot.pixels)
		slot.pixels = nil
	}
	if slot.depth != nil {
		c.allocator.free(slot.depth)
		slot.depth = nil
	}
	if slot.samples != nil {
		c.allocator.free(slot.samples)
		slot.samples = nil
	}
}

fn (c &Context) backend_begin_pass(slot &ImageSlot, pass Pass) {
	if pass.load == .clear {
		slot.clear(pass.clear_color)
		total_samples :: slot.desc.width * slot.desc.height * slot.desc.sample_count
		if slot.depth != nil {
			for i := 0; i < total_samples; i++ {
				slot.depth[i] = 1.0
			}
		}
		if slot.samples != nil {
			samples := slot.samples
			for i := 0; i < total_samples; i++ {
				offset :: i * 4
				samples[offset] = pass.clear_color.r
				samples[offset + 1] = pass.clear_color.g
				samples[offset + 2] = pass.clear_color.b
				samples[offset + 3] = pass.clear_color.a
			}
		}
	}
}

fn (c &Context) backend_make_buffer(slot &BufferSlot) ! {
	data :: &u8(c.allocator.alloc(u64(slot.desc.size)))
	if data == nil {
		return error('gfx: soft backend buffer allocation of ${slot.desc.size} bytes failed'@error)
	}
	if slot.desc.data != nil {
		mem.memcpy(data, slot.desc.data, isize(slot.desc.size))
	} else {
		mem.memset(data, 0, isize(slot.desc.size))
	}
	slot.data = data
}

fn (c &Context) backend_update_buffer(slot &BufferSlot, data &void, size int) {
	mem.memcpy(slot.data, data, isize(size))
}

fn (c &Context) backend_discard_buffer(slot &BufferSlot) {
	if slot.data != nil {
		c.allocator.free(slot.data)
		slot.data = nil
	}
}

fn (c &Context) backend_discard_pipeline(slot &PipelineSlot) {}

// backend_make_shader compiles WSL source of `slot`. Empty source = builtin vertex color * texture * tint program.
fn (c &Context) backend_make_shader(slot &ShaderSlot) ! {
	if slot.desc.source == '' {
		return
	}
	program :: compile_shader(slot.desc.source, c.allocator)
	if !program.valid {
		return error('gfx: shader compile failed: ${program.err}'@error)
	}
	slot.program = program
}

fn (c &Context) backend_discard_shader(slot &ShaderSlot) {
	if slot.program.valid {
		program_free(&slot.program)
		slot.program.valid = false
	}
}

// backend_end_pass resolves MSAA samples into the target pixels.
fn (c &Context) backend_end_pass() {
	slot :: c.soft_target()
	if slot.samples == nil {
		return
	}
	sample_count :: slot.desc.sample_count
	pixel_count :: slot.desc.width * slot.desc.height
	samples :: slot.samples
	pixels := slot.pixels
	for i := 0; i < pixel_count; i++ {
		sum_r := 0
		sum_g := 0
		sum_b := 0
		sum_a := 0
		first_sample_offset :: i * sample_count * 4
		for sample := 0; sample < sample_count; sample++ {
			offset :: first_sample_offset + (sample * 4)
			sum_r += int(samples[offset])
			sum_g += int(samples[offset + 1])
			sum_b += int(samples[offset + 2])
			sum_a += int(samples[offset + 3])
		}
		offset :: i * 4
		pixels[offset] = u8(sum_r / sample_count)
		pixels[offset + 1] = u8(sum_g / sample_count)
		pixels[offset + 2] = u8(sum_b / sample_count)
		pixels[offset + 3] = u8(sum_a / sample_count)
	}
}

// backend_commit finishes a frame, the soft backend renders eagerly.
fn (c &Context) backend_commit() {}

fn (c &Context) backend_update_image(slot &ImageSlot, src []u8) ! {
	if slot.pixels == nil {
		return error('gfx: image has no pixel memory'@error)
	}
	mem.memcpy(slot.pixels, src.data, isize(slot.desc.width * slot.desc.height * 4))
}

fn (c &Context) backend_read_pixels(slot &ImageSlot, dst []u8) ! {
	if slot.pixels == nil {
		return error('gfx: image has no pixel memory'@error)
	}
	mem.memcpy(dst.data, slot.pixels, isize(slot.desc.width * slot.desc.height * 4))
}

fn (c &Context) backend_read_region(slot &ImageSlot, x int, y int, width int, height int, dst []u8) ! {
	if slot.pixels == nil {
		return error('gfx: image has no pixel memory'@error)
	}
	row_bytes :: width * 4
	for row := 0; row < height; row++ {
		src_offset :: (((y + row) * slot.desc.width) + x) * 4
		mem.memcpy(&u8(dst.data) + (row * row_bytes), slot.pixels + src_offset, isize(row_bytes))
	}
}

fn (c &Context) backend_draw_point(x int, y int) {
	slot := c.soft_target()
	slot.set_pixel(c.state.scissor, x, y, c.state.color)
}

// backend_draw_line rasterizes a line with the Bresenham algorithm, or Wu style alpha blended with `set_aa(true)`.
fn (c &Context) backend_draw_line(x0 int, y0 int, x1 int, y1 int) {
	slot := c.soft_target()
	if c.state.aa && !(x0 == x1 || y0 == y1) {
		c.soft_draw_line_aa(slot, x0, y0, x1, y1)
		return
	}
	color :: c.state.color
	x := x0
	y := y0
	dx := x1 - x0
	if dx < 0 {
		dx = -dx
	}
	dy := y1 - y0
	if dy < 0 {
		dy = -dy
	}
	dy = -dy
	step_x := 1
	if x0 >= x1 {
		step_x = -1
	}
	step_y := 1
	if y0 >= y1 {
		step_y = -1
	}
	error_term := dx + dy
	for {
		slot.set_pixel(c.state.scissor, x, y, color)
		if x == x1 && y == y1 {
			break
		}
		double_error :: 2 * error_term
		if double_error >= dy {
			error_term += dy
			x += step_x
		}
		if double_error <= dx {
			error_term += dx
			y += step_y
		}
	}
}

fn (c &Context) backend_draw_rect(x int, y int, width int, height int) {
	c.backend_fill_rect(x, y, width, 1)
	c.backend_fill_rect(x, y + height - 1, width, 1)
	c.backend_fill_rect(x, y + 1, 1, height - 2)
	c.backend_fill_rect(x + width - 1, y + 1, 1, height - 2)
}

fn (c &Context) backend_fill_rect(x int, y int, width int, height int) {
	slot := c.soft_target()
	color :: c.state.color
	x0 := x
	if x0 < 0 {
		x0 = 0
	}
	y0 := y
	if y0 < 0 {
		y0 = 0
	}
	x1 := x + width
	if x1 > slot.desc.width {
		x1 = slot.desc.width
	}
	y1 := y + height
	if y1 > slot.desc.height {
		y1 = slot.desc.height
	}
	for py := y0; py < y1; py++ {
		for px := x0; px < x1; px++ {
			slot.set_pixel(c.state.scissor, px, py, color)
		}
	}
}

// backend_fill_triangle fills a triangle of any winding, with alpha blended edges if `set_aa(true)`.
fn (c &Context) backend_fill_triangle(x0 int, y0 int, x1 int, y1 int, x2 int, y2 int) {
	slot := c.soft_target()
	if c.state.aa {
		c.soft_fill_triangle_aa(slot, x0, y0, x1, y1, x2, y2)
		return
	}
	color :: c.state.color
	area :: soft_edge(x0, y0, x1, y1, x2, y2)
	if area == 0 {
		return
	}
	winding_sign := 1
	if area < 0 {
		winding_sign = -1
	}
	min_x := soft_min3(x0, x1, x2)
	min_y := soft_min3(y0, y1, y2)
	max_x := soft_max3(x0, x1, x2)
	max_y := soft_max3(y0, y1, y2)
	if min_x < 0 {
		min_x = 0
	}
	if min_y < 0 {
		min_y = 0
	}
	if max_x > slot.desc.width - 1 {
		max_x = slot.desc.width - 1
	}
	if max_y > slot.desc.height - 1 {
		max_y = slot.desc.height - 1
	}
	// pixel is inside if all three integer edge functions are non-negative
	for py := min_y; py <= max_y; py++ {
		for px := min_x; px <= max_x; px++ {
			edge0 :: winding_sign * soft_edge(x1, y1, x2, y2, px, py)
			edge1 :: winding_sign * soft_edge(x2, y2, x0, y0, px, py)
			edge2 :: winding_sign * soft_edge(x0, y0, x1, y1, px, py)
			if edge0 >= 0 && edge1 >= 0 && edge2 >= 0 {
				slot.set_pixel(c.state.scissor, px, py, color)
			}
		}
	}
}

fn (c &Context) soft_target() &ImageSlot {
	return c.image_slot(c.pass_target) or { panic('gfx: draw call outside a pass: ${err.msg()}') }
}

fn (s &ImageSlot) clear(color Color) {
	pixel_count :: s.desc.width * s.desc.height
	if color.r == color.g && color.g == color.b && color.b == color.a {
		mem.memset(s.pixels, int(color.r), isize(pixel_count * 4))
		return
	}
	pixels := s.pixels
	for i := 0; i < pixel_count; i++ {
		offset :: i * 4
		pixels[offset] = color.r
		pixels[offset + 1] = color.g
		pixels[offset + 2] = color.b
		pixels[offset + 3] = color.a
	}
}

// set_pixel writes `color` at (`x`, `y`) if inside target and `scissor`, src-over blended if `color.a < 255`.
// zero size `scissor` = no clip.
fn (s &ImageSlot) set_pixel(scissor Rect, x int, y int, color Color) {
	if x < 0 || y < 0 || x >= s.desc.width || y >= s.desc.height {
		return
	}
	if scissor.w > 0 && scissor.h > 0
		&& (x < scissor.x || y < scissor.y || x >= scissor.x + scissor.w || y >= scissor.y + scissor.h) {
		return
	}
	if s.samples != nil {
		// 2D primitive writes all samples of an MSAA pixel
		sample_count :: s.desc.sample_count
		first_sample_offset :: (((y * s.desc.width) + x) * sample_count) * 4
		for sample := 0; sample < sample_count; sample++ {
			soft_store_rgba(s.samples, first_sample_offset + (sample * 4), color)
		}
		return
	}
	pixels := s.pixels
	offset :: ((y * s.desc.width) + x) * 4
	if color.a == 255 {
		pixels[offset] = color.r
		pixels[offset + 1] = color.g
		pixels[offset + 2] = color.b
		pixels[offset + 3] = 255
		return
	}
	if color.a == 0 {
		return
	}
	alpha :: int(color.a)
	inv_alpha :: 255 - alpha
	pixels[offset] = u8(((int(color.r) * alpha) + (int(pixels[offset]) * inv_alpha)) / 255)
	pixels[offset + 1] = u8(((int(color.g) * alpha) + (int(pixels[offset + 1]) * inv_alpha)) / 255)
	pixels[offset + 2] = u8(((int(color.b) * alpha) + (int(pixels[offset + 2]) * inv_alpha)) / 255)
	pixels[offset + 3] = u8(alpha + ((int(pixels[offset + 3]) * inv_alpha) / 255))
}

// soft_edge returns the signed edge function of (`ax`, `ay`)-(`bx`, `by`) at (`px`, `py`).
fn soft_edge(ax int, ay int, bx int, by int, px int, py int) int {
	return ((bx - ax) * (py - ay)) - ((by - ay) * (px - ax))
}

fn soft_min3(a int, b int, c int) int {
	smallest := a
	if b < smallest {
		smallest = b
	}
	if c < smallest {
		smallest = c
	}
	return smallest
}

fn soft_max3(a int, b int, c int) int {
	largest := a
	if b > largest {
		largest = b
	}
	if c > largest {
		largest = c
	}
	return largest
}

// SoftVertex is one screen space vertex of the soft `draw` path, `depth` runs from 0.0 at near to 1.0 at far.
struct SoftVertex {
	x          f32
	y          f32
	depth      f32
	inv_clip_w f32
	r          f32
	g          f32
	b          f32
	a          f32
	u          f32
	v          f32
}

// ClipVertex is one clip space vertex before the near plane clip and projection.
struct ClipVertex {
	x            f32
	y            f32
	z            f32
	w            f32
	r            f32
	g            f32
	b            f32
	a            f32
	u            f32
	v            f32
	is_in_bounds bool
}

// backend_draw assembles, near-clips, transforms and rasterizes `count` elements at `base`.
fn (c &Context) backend_draw(base int, count int) {
	target := c.soft_target()
	pipeline := c.pipeline_slot(c.applied_pipeline) or { return }
	vertex_slot := c.buffer_slot(c.applied_vertex_buffer) or { return }
	if pipeline.primitive == .triangles {
		triangle_count :: count / 3
		for triangle := 0; triangle < triangle_count; triangle++ {
			first :: triangle * 3
			v0 := c.soft_fetch_clip_vertex(pipeline, vertex_slot, c.soft_element_index(base, first))
			v1 := c.soft_fetch_clip_vertex(pipeline, vertex_slot, c.soft_element_index(base, first + 1))
			v2 := c.soft_fetch_clip_vertex(pipeline, vertex_slot, c.soft_element_index(base, first + 2))
			if !v0.is_in_bounds || !v1.is_in_bounds || !v2.is_in_bounds {
				continue
			}
			c.soft_clip_and_raster_triangle(target, pipeline, v0, v1, v2)
		}
		return
	}
	if pipeline.primitive == .lines {
		line_count :: count / 2
		for line := 0; line < line_count; line++ {
			first :: line * 2
			v0 := c.soft_fetch_clip_vertex(pipeline, vertex_slot, c.soft_element_index(base, first))
			v1 := c.soft_fetch_clip_vertex(pipeline, vertex_slot, c.soft_element_index(base, first + 1))
			if !v0.is_in_bounds || !v1.is_in_bounds {
				continue
			}
			c.soft_clip_and_draw_line(target, v0, v1)
		}
		return
	}
	for i := 0; i < count; i++ {
		vertex := c.soft_fetch_clip_vertex(pipeline, vertex_slot, c.soft_element_index(base, i))
		if !vertex.is_in_bounds || vertex.w <= c_soft_clip_epsilon || vertex.z < 0.0 || vertex.z > vertex.w {
			continue
		}
		screen_vertex :: c.soft_project(target, vertex)
		target.set_pixel(c.state.scissor, int(screen_vertex.x), int(screen_vertex.y), soft_vertex_color(screen_vertex, c.uniforms.tint))
	}
}

c_soft_clip_epsilon :: f32(0.000001) // near and far plane tolerance of clip in `w` units

// soft_element_index returns element `element` of the draw, a u16 of the applied index buffer or `base + element`.
// `-1` marks an out of bounds index read.
fn (c &Context) soft_element_index(base int, element int) int {
	slot :: c.buffer_slot(c.applied_index_buffer) or { return base + element }
	offset :: (base + element) * 2
	if offset < 0 || offset + 2 > slot.desc.size {
		return -1
	}
	return int(slot.data[offset]) | (int(slot.data[offset + 1]) << 8)
}

fn (c &Context) soft_fetch_clip_vertex(pipeline &PipelineSlot, vertex_slot &BufferSlot, index int) ClipVertex {
	vertex := ClipVertex{
		r: 1.0
		g: 1.0
		b: 1.0
		a: 1.0
	}
	vertex_offset :: index * pipeline.stride
	if index < 0 || vertex_offset + pipeline.stride > vertex_slot.desc.size {
		return vertex
	}
	position := vec4(0.0, 0.0, 0.0, 1.0)
	position_ptr :: vertex_slot.data + (vertex_offset + pipeline.position_offset)
	if pipeline.position_format == .float2 {
		position.x = $to.<f32>(position_ptr)
		position.y = $to.<f32>(position_ptr + 4)
	}
	if pipeline.position_format == .float3 {
		position.x = $to.<f32>(position_ptr)
		position.y = $to.<f32>(position_ptr + 4)
		position.z = $to.<f32>(position_ptr + 8)
	}
	if pipeline.position_format == .float4 {
		position.x = $to.<f32>(position_ptr)
		position.y = $to.<f32>(position_ptr + 4)
		position.z = $to.<f32>(position_ptr + 8)
		position.w = $to.<f32>(position_ptr + 12)
	}
	if pipeline.color_offset >= 0 {
		color_ptr :: vertex_slot.data + (vertex_offset + pipeline.color_offset)
		if pipeline.color_format == .float4 {
			vertex.r = $to.<f32>(color_ptr)
			vertex.g = $to.<f32>(color_ptr + 4)
			vertex.b = $to.<f32>(color_ptr + 8)
			vertex.a = $to.<f32>(color_ptr + 12)
		}
		if pipeline.color_format == .ubyte4n {
			vertex.r = f32(color_ptr[0]) / 255.0
			vertex.g = f32(color_ptr[1]) / 255.0
			vertex.b = f32(color_ptr[2]) / 255.0
			vertex.a = f32(color_ptr[3]) / 255.0
		}
	}
	if pipeline.uv_offset >= 0 {
		uv_ptr :: vertex_slot.data + (vertex_offset + pipeline.uv_offset)
		vertex.u = $to.<f32>(uv_ptr)
		vertex.v = $to.<f32>(uv_ptr + 4)
	}
	clip :: c.uniforms.mvp.mul_vec4(position)
	vertex.x = clip.x
	vertex.y = clip.y
	vertex.z = clip.z
	vertex.w = clip.w
	vertex.is_in_bounds = true
	return vertex
}

// soft_project maps a clip space vertex to screen space through `c.state.viewport`, a zero size is the whole target.
fn (c &Context) soft_project(target &ImageSlot, clip_vertex ClipVertex) SoftVertex {
	viewport := c.state.viewport
	if viewport.w <= 0 || viewport.h <= 0 {
		viewport = Rect{
			x: 0
			y: 0
			w: target.desc.width
			h: target.desc.height
		}
	}
	inv_clip_w :: 1.0 / clip_vertex.w
	return SoftVertex{
		x:          ((((clip_vertex.x * inv_clip_w) * 0.5) + 0.5) * f32(viewport.w)) + f32(viewport.x)
		y:          ((1.0 - (((clip_vertex.y * inv_clip_w) * 0.5) + 0.5)) * f32(viewport.h)) + f32(viewport.y)
		depth:      clip_vertex.z * inv_clip_w
		inv_clip_w: inv_clip_w
		r:          clip_vertex.r
		g:          clip_vertex.g
		b:          clip_vertex.b
		a:          clip_vertex.a
		u:          clip_vertex.u
		v:          clip_vertex.v
	}
}

// soft_near_lerp returns the vertex on the near plane `z = 0` between `a` (in front) and `b` (behind).
fn soft_near_lerp(a ClipVertex, b ClipVertex) ClipVertex {
	a_distance :: a.z
	b_distance :: b.z
	return soft_clip_lerp(a, b, a_distance / (a_distance - b_distance))
}

// soft_far_lerp returns the vertex on the far plane `w - z = 0` between `a` (inside) and `b` (beyond).
fn soft_far_lerp(a ClipVertex, b ClipVertex) ClipVertex {
	a_distance :: a.w - a.z
	b_distance :: b.w - b.z
	return soft_clip_lerp(a, b, a_distance / (a_distance - b_distance))
}

fn soft_clip_lerp(a ClipVertex, b ClipVertex, t f32) ClipVertex {
	return ClipVertex{
		x:            a.x + ((b.x - a.x) * t)
		y:            a.y + ((b.y - a.y) * t)
		z:            a.z + ((b.z - a.z) * t)
		w:            a.w + ((b.w - a.w) * t)
		r:            a.r + ((b.r - a.r) * t)
		g:            a.g + ((b.g - a.g) * t)
		b:            a.b + ((b.b - a.b) * t)
		a:            a.a + ((b.a - a.a) * t)
		u:            a.u + ((b.u - a.u) * t)
		v:            a.v + ((b.v - a.v) * t)
		is_in_bounds: true
	}
}

// soft_clip_and_raster_triangle clips a clip space triangle against the near plane and rasterizes (up to 4 surviving vertices).
fn (c &Context) soft_clip_and_raster_triangle(target &ImageSlot, pipeline &PipelineSlot, v0 ClipVertex, v1 ClipVertex, v2 ClipVertex) {
	// Sutherland-Hodgman keeps inside vertices and the crossing points of straddling edges
	triangle := [3]ClipVertex{}
	triangle[0] = v0
	triangle[1] = v1
	triangle[2] = v2
	clipped := [4]ClipVertex{}
	clipped_count := 0
	for i := 0; i < 3; i++ {
		current :: triangle[i]
		next :: triangle[(i + 1) % 3]
		is_current_inside :: current.z > -c_soft_clip_epsilon
		is_next_inside :: next.z > -c_soft_clip_epsilon
		if is_current_inside {
			clipped[clipped_count] = current
			clipped_count++
		}
		if is_current_inside != is_next_inside {
			clipped[clipped_count] = soft_near_lerp(current, next)
			clipped_count++
		}
	}
	// fan-triangulate the convex clipped polygon.
	// raster is winding agnostic so vertex order does not mater
	for i := 1; i + 1 < clipped_count; i++ {
		c.soft_clip_far_triangle(target, pipeline, clipped[0], clipped[i], clipped[i + 1])
	}
}

// soft_clip_far_triangle clips near-clipped triangle against far plane (`z <= w`) and rasterizes the rest.
fn (c &Context) soft_clip_far_triangle(target &ImageSlot, pipeline &PipelineSlot, v0 ClipVertex, v1 ClipVertex, v2 ClipVertex) {
	is_v0_inside :: v0.w - v0.z > -c_soft_clip_epsilon
	is_v1_inside :: v1.w - v1.z > -c_soft_clip_epsilon
	is_v2_inside :: v2.w - v2.z > -c_soft_clip_epsilon
	if !is_v0_inside && !is_v1_inside && !is_v2_inside {
		return
	}
	if is_v0_inside && is_v1_inside && is_v2_inside {
		c.soft_raster_triangle(target, pipeline, c.soft_project(target, v0), c.soft_project(target, v1), c.soft_project(target, v2))
		return
	}
	// rotate so `first` is inside
	first := v0
	second := v1
	third := v2
	if !is_v0_inside {
		if is_v1_inside {
			first = v1
			second = v2
			third = v0
		} else {
			first = v2
			second = v0
			third = v1
		}
	}
	is_second_inside :: second.w - second.z > -c_soft_clip_epsilon
	is_third_inside :: third.w - third.z > -c_soft_clip_epsilon
	if is_second_inside && !is_third_inside {
		far0 :: soft_far_lerp(second, third)
		far1 :: soft_far_lerp(first, third)
		screen_first :: c.soft_project(target, first)
		screen_second :: c.soft_project(target, second)
		screen_far0 :: c.soft_project(target, far0)
		screen_far1 :: c.soft_project(target, far1)
		c.soft_raster_triangle(target, pipeline, screen_first, screen_second, screen_far0)
		c.soft_raster_triangle(target, pipeline, screen_first, screen_far0, screen_far1)
		return
	}
	if !is_second_inside && is_third_inside {
		far0 :: soft_far_lerp(first, second)
		far1 :: soft_far_lerp(third, second)
		screen_first :: c.soft_project(target, first)
		screen_third :: c.soft_project(target, third)
		screen_far0 :: c.soft_project(target, far0)
		screen_far1 :: c.soft_project(target, far1)
		c.soft_raster_triangle(target, pipeline, screen_first, screen_far0, screen_far1)
		c.soft_raster_triangle(target, pipeline, screen_first, screen_far1, screen_third)
		return
	}
	far0 :: soft_far_lerp(first, second)
	far1 :: soft_far_lerp(first, third)
	c.soft_raster_triangle(target, pipeline, c.soft_project(target, first), c.soft_project(target, far0), c.soft_project(target, far1))
}

// soft_clip_and_draw_line clips a clip space segment against the near and far plane and
// draws the surviving part with the Bresenham path, flat colored by vertex 0.
fn (c &Context) soft_clip_and_draw_line(target &ImageSlot, v0 ClipVertex, v1 ClipVertex) {
	a := v0
	b := v1
	is_a_inside :: a.z > -c_soft_clip_epsilon
	is_b_inside :: b.z > -c_soft_clip_epsilon
	if !is_a_inside && !is_b_inside {
		return
	}
	if !is_a_inside {
		a = soft_near_lerp(b, a)
	}
	if !is_b_inside {
		b = soft_near_lerp(a, b)
	}
	is_a_before_far :: a.w - a.z > -c_soft_clip_epsilon
	is_b_before_far :: b.w - b.z > -c_soft_clip_epsilon
	if !is_a_before_far && !is_b_before_far {
		return
	}
	if !is_a_before_far {
		a = soft_far_lerp(b, a)
	}
	if !is_b_before_far {
		b = soft_far_lerp(a, b)
	}
	screen_a :: c.soft_project(target, a)
	screen_b :: c.soft_project(target, b)
	saved_color :: c.state.color
	c.state.color = soft_vertex_color(screen_a, c.uniforms.tint)
	c.backend_draw_line(int(screen_a.x), int(screen_a.y), int(screen_b.x), int(screen_b.y))
	c.state.color = saved_color
}

fn soft_vertex_color(vertex SoftVertex, tint Color) Color {
	return Color{
		r: soft_unorm8(vertex.r * (f32(tint.r) / 255.0))
		g: soft_unorm8(vertex.g * (f32(tint.g) / 255.0))
		b: soft_unorm8(vertex.b * (f32(tint.b) / 255.0))
		a: soft_unorm8(vertex.a * (f32(tint.a) / 255.0))
	}
}

// soft_raster_triangle rasterizes a screen space triangle (of any winding).
fn (c &Context) soft_raster_triangle(target &ImageSlot, pipeline &PipelineSlot, v0 SoftVertex, v1 SoftVertex, v2 SoftVertex) {
	area :: soft_edge_f(v0.x, v0.y, v1.x, v1.y, v2.x, v2.y)
	if area == 0.0 {
		return
	}
	inv_area :: 1.0 / area
	min_x := int(soft_min3f(v0.x, v1.x, v2.x))
	min_y := int(soft_min3f(v0.y, v1.y, v2.y))
	max_x := int(soft_max3f(v0.x, v1.x, v2.x)) + 1
	max_y := int(soft_max3f(v0.y, v1.y, v2.y)) + 1
	if min_x < 0 {
		min_x = 0
	}
	if min_y < 0 {
		min_y = 0
	}
	if max_x > target.desc.width - 1 {
		max_x = target.desc.width - 1
	}
	if max_y > target.desc.height - 1 {
		max_y = target.desc.height - 1
	}
	scissor :: c.state.scissor
	if scissor.w > 0 && scissor.h > 0 {
		if min_x < scissor.x {
			min_x = scissor.x
		}
		if min_y < scissor.y {
			min_y = scissor.y
		}
		if max_x > scissor.x + scissor.w - 1 {
			max_x = scissor.x + scissor.w - 1
		}
		if max_y > scissor.y + scissor.h - 1 {
			max_y = scissor.y + scissor.h - 1
		}
	}
	owns_edge0 :: soft_owns_edge(v1, v2, inv_area)
	owns_edge1 :: soft_owns_edge(v2, v0, inv_area)
	owns_edge2 :: soft_owns_edge(v0, v1, inv_area)
	tint :: c.uniforms.tint
	tint_r :: f32(tint.r) / 255.0
	tint_g :: f32(tint.g) / 255.0
	tint_b :: f32(tint.b) / 255.0
	tint_a :: f32(tint.a) / 255.0
	texture :: c.soft_applied_image()
	is_textured :: pipeline.uv_offset >= 0 && texture != nil
	sampler := SamplerDesc{}
	sampler_slot :: c.soft_applied_sampler()
	if sampler_slot != nil {
		sampler = sampler_slot.desc
	}
	program :: c.soft_pipeline_program(pipeline)
	has_program :: program != nil
	registers := []SVec4{len: c_shader_max_regs, @allocator: c.allocator}
	for py := min_y; py <= max_y; py++ {
		for px := min_x; px <= max_x; px++ {
			// color and depth are interpolated barycentrically at pixel centers
			center_x :: f32(px) + 0.5
			center_y :: f32(py) + 0.5
			bary0 :: soft_edge_f(v1.x, v1.y, v2.x, v2.y, center_x, center_y) * inv_area
			bary1 :: soft_edge_f(v2.x, v2.y, v0.x, v0.y, center_x, center_y) * inv_area
			bary2 :: soft_edge_f(v0.x, v0.y, v1.x, v1.y, center_x, center_y) * inv_area
			if target.samples == nil
				&& !(soft_is_inside(bary0, owns_edge0) && soft_is_inside(bary1, owns_edge1) && soft_is_inside(bary2, owns_edge2)) {
				continue
			}
			pixel_index :: (py * target.desc.width) + px
			if target.samples == nil {
				depth :: (bary0 * v0.depth) + (bary1 * v1.depth) + (bary2 * v2.depth)
				if target.depth != nil && !soft_is_depth_passing(pipeline.depth_compare, depth, target.depth[pixel_index]) {
					continue
				}
				if pipeline.depth_write && target.depth != nil {
					target.depth[pixel_index] = depth
				}
			}
			inv_clip_w :: (bary0 * v0.inv_clip_w) + (bary1 * v1.inv_clip_w) + (bary2 * v2.inv_clip_w)
			lerp_r :: (bary0 * v0.r) + (bary1 * v1.r) + (bary2 * v2.r)
			lerp_g :: (bary0 * v0.g) + (bary1 * v1.g) + (bary2 * v2.g)
			lerp_b :: (bary0 * v0.b) + (bary1 * v1.b) + (bary2 * v2.b)
			lerp_a :: (bary0 * v0.a) + (bary1 * v1.a) + (bary2 * v2.a)
			tex_u := f32(0.0)
			tex_v := f32(0.0)
			if inv_clip_w > 0.0 {
				// interpolate `uv / w` and divide by `1 / w` for perspective correct uv
				tex_u = ((bary0 * (v0.u * v0.inv_clip_w)) + (bary1 * (v1.u * v1.inv_clip_w)) + (bary2 * (v2.u * v2.inv_clip_w))) / inv_clip_w
				tex_v = ((bary0 * (v0.v * v0.inv_clip_w)) + (bary1 * (v1.v * v1.inv_clip_w)) + (bary2 * (v2.v * v2.inv_clip_w))) / inv_clip_w
			}
			color := Color{}
			if has_program {
				inputs := ShaderInputs{
					input0:      SVec4{
						x: lerp_r
						y: lerp_g
						z: lerp_b
						w: lerp_a
					}
					input1:      SVec4{
						x: tex_u
						y: tex_v
					}
					input2:      SVec4{
						x: f32(px)
						y: f32(py)
					}
					tint:        SVec4{
						x: tint_r
						y: tint_g
						z: tint_b
						w: tint_a
					}
					texture:     texture
					sampler:     sampler
					has_texture: is_textured
				}
				color = shader_run_program(program, &inputs, &registers)
			} else {
				r := lerp_r * tint_r
				g := lerp_g * tint_g
				b := lerp_b * tint_b
				a := lerp_a * tint_a
				if is_textured && inv_clip_w > 0.0 {
					texel :: texture.sample(sampler, tex_u, tex_v)
					r *= texel.r
					g *= texel.g
					b *= texel.b
					a *= texel.a
				}
				color = Color{
					r: soft_unorm8(r)
					g: soft_unorm8(g)
					b: soft_unorm8(b)
					a: soft_unorm8(a)
				}
			}
			if target.samples != nil {
				target.write_msaa_samples(pipeline, v0, v1, v2, inv_area, px, py, pixel_index, color)
				continue
			}
			target.set_pixel(c.state.scissor, px, py, color)
		}
	}
	registers.free()
}

// write_msaa_samples writes `color`, shaded once at the pixel center, into all depth passing samples
// of the pixel inside the triangle.
fn (s &ImageSlot) write_msaa_samples(pipeline &PipelineSlot, v0 SoftVertex, v1 SoftVertex, v2 SoftVertex, inv_area f32, px int, py int, pixel_index int, color Color) {
	sample_count :: s.desc.sample_count
	for sample := 0; sample < sample_count; sample++ {
		sample_x :: f32(px) + 0.5 + soft_sample_offset(sample_count, sample)
		sample_y :: f32(py) + 0.5 + soft_sample_offset(sample_count, (sample * 7) % sample_count)
		bary0 :: soft_edge_f(v1.x, v1.y, v2.x, v2.y, sample_x, sample_y) * inv_area
		bary1 :: soft_edge_f(v2.x, v2.y, v0.x, v0.y, sample_x, sample_y) * inv_area
		bary2 :: soft_edge_f(v0.x, v0.y, v1.x, v1.y, sample_x, sample_y) * inv_area
		if !(soft_is_inside(bary0, soft_owns_edge(v1, v2, inv_area)) && soft_is_inside(bary1, soft_owns_edge(v2, v0, inv_area)) && soft_is_inside(bary2, soft_owns_edge(v0, v1, inv_area))) {
			continue
		}
		sample_index :: (pixel_index * sample_count) + sample
		depth :: (bary0 * v0.depth) + (bary1 * v1.depth) + (bary2 * v2.depth)
		if s.depth != nil && !soft_is_depth_passing(pipeline.depth_compare, depth, s.depth[sample_index]) {
			continue
		}
		if pipeline.depth_write && s.depth != nil {
			s.depth[sample_index] = depth
		}
		soft_store_rgba(s.samples, sample_index * 4, color)
	}
}

// soft_owns_edge returns `true` if samples exactly on the edge from `a` to `b` belong to the triangle. Of two
// triangles sharing an edge exactly one owns it, so no sample is drawn twice.
fn soft_owns_edge(a SoftVertex, b SoftVertex, inv_area f32) bool {
	inward_step_x :: (a.y - b.y) * inv_area
	inward_step_y :: (b.x - a.x) * inv_area
	return inward_step_x > 0.0 || (inward_step_x == 0.0 && inward_step_y > 0.0)
}

// soft_is_inside returns `true` if a sample with the barycentric weight `bary` is inside an edge, or on
// it and the triangle owns the edge.
fn soft_is_inside(bary f32, owns_edge bool) bool {
	return bary > 0.0 || (bary == 0.0 && owns_edge)
}

// soft_sample_offset returns the n-rooks offset of `sample` in a pixel.
fn soft_sample_offset(sample_count int, sample int) f32 {
	return ((f32(sample) + 0.5) / f32(sample_count)) - 0.5
}

// soft_store_rgba writes `color` at byte offset `offset` of `rgba`, src-over blended if `color.a < 255`.
fn soft_store_rgba(rgba &u8, offset int, color Color) {
	if color.a == 255 {
		rgba[offset] = color.r
		rgba[offset + 1] = color.g
		rgba[offset + 2] = color.b
		rgba[offset + 3] = 255
		return
	}
	if color.a == 0 {
		return
	}
	alpha :: int(color.a)
	inv_alpha :: 255 - alpha
	rgba[offset] = u8(((int(color.r) * alpha) + (int(rgba[offset]) * inv_alpha)) / 255)
	rgba[offset + 1] = u8(((int(color.g) * alpha) + (int(rgba[offset + 1]) * inv_alpha)) / 255)
	rgba[offset + 2] = u8(((int(color.b) * alpha) + (int(rgba[offset + 2]) * inv_alpha)) / 255)
	rgba[offset + 3] = u8(alpha + ((int(rgba[offset + 3]) * inv_alpha) / 255))
}

fn (c &Context) soft_applied_image() &ImageSlot {
	slot :: c.image_slot(c.applied_image) or { return nil }
	return slot
}

fn (c &Context) soft_applied_sampler() &SamplerSlot {
	slot :: c.sampler_slot(c.applied_sampler) or { return nil }
	return slot
}

// SoftTexel is a sampled texel as 0.0-1.0 floats.
struct SoftTexel {
	r f32
	g f32
	b f32
	a f32
}

fn (s &ImageSlot) sample(sampler SamplerDesc, u f32, v f32) SoftTexel {
	if sampler.mag_filter == .linear {
		return s.sample_linear(sampler, u, v)
	}
	width :: s.desc.width
	height :: s.desc.height
	x :: soft_wrap_texel(sampler.wrap_u, int(soft_wrap(sampler.wrap_u, u) * f32(width)), width)
	y :: soft_wrap_texel(sampler.wrap_v, int(soft_wrap(sampler.wrap_v, v) * f32(height)), height)
	return s.texel(x, y)
}

fn (s &ImageSlot) sample_linear(sampler SamplerDesc, u f32, v f32) SoftTexel {
	width :: s.desc.width
	height :: s.desc.height
	texel_x :: (soft_wrap(sampler.wrap_u, u) * f32(width)) - 0.5
	texel_y :: (soft_wrap(sampler.wrap_v, v) * f32(height)) - 0.5
	x0 := int(texel_x)
	if texel_x < 0.0 {
		x0--
	}
	y0 := int(texel_y)
	if texel_y < 0.0 {
		y0--
	}
	frac_x :: texel_x - f32(x0)
	frac_y :: texel_y - f32(y0)
	left :: soft_wrap_texel(sampler.wrap_u, x0, width)
	right :: soft_wrap_texel(sampler.wrap_u, x0 + 1, width)
	top :: soft_wrap_texel(sampler.wrap_v, y0, height)
	bottom :: soft_wrap_texel(sampler.wrap_v, y0 + 1, height)
	top_left :: s.texel(left, top)
	top_right :: s.texel(right, top)
	bottom_left :: s.texel(left, bottom)
	bottom_right :: s.texel(right, bottom)
	return SoftTexel{
		r: soft_bilerp(top_left.r, top_right.r, bottom_left.r, bottom_right.r, frac_x, frac_y)
		g: soft_bilerp(top_left.g, top_right.g, bottom_left.g, bottom_right.g, frac_x, frac_y)
		b: soft_bilerp(top_left.b, top_right.b, bottom_left.b, bottom_right.b, frac_x, frac_y)
		a: soft_bilerp(top_left.a, top_right.a, bottom_left.a, bottom_right.a, frac_x, frac_y)
	}
}

fn soft_bilerp(top_left f32, top_right f32, bottom_left f32, bottom_right f32, frac_x f32, frac_y f32) f32 {
	top :: top_left + ((top_right - top_left) * frac_x)
	bottom :: bottom_left + ((bottom_right - bottom_left) * frac_x)
	return top + ((bottom - top) * frac_y)
}

fn (s &ImageSlot) texel(x int, y int) SoftTexel {
	offset :: ((y * s.desc.width) + x) * 4
	pixels :: s.pixels
	return SoftTexel{
		r: f32(pixels[offset]) / 255.0
		g: f32(pixels[offset + 1]) / 255.0
		b: f32(pixels[offset + 2]) / 255.0
		a: f32(pixels[offset + 3]) / 255.0
	}
}

fn soft_wrap(wrap Wrap, coord f32) f32 {
	if wrap == .clamp_to_edge {
		return soft_clamp01(coord)
	}
	whole := int(coord)
	if coord < 0.0 {
		whole--
	}
	fract :: coord - f32(whole)
	if wrap == .mirrored_repeat && whole % 2 != 0 {
		return 1.0 - fract
	}
	return fract
}

fn soft_wrap_texel(wrap Wrap, index int, size int) int {
	if wrap == .clamp_to_edge {
		if index < 0 {
			return 0
		}
		if index >= size {
			return size - 1
		}
		return index
	}
	wrapped := index % size
	if wrapped < 0 {
		wrapped += size
	}
	return wrapped
}

fn soft_is_depth_passing(compare CompareFunc, depth f32, stored_depth f32) bool {
	return match compare {
		.always { true }
		.never { false }
		.less { depth < stored_depth }
		.less_equal { depth <= stored_depth }
		.greater { depth > stored_depth }
		.greater_equal { depth >= stored_depth }
		.equal { depth == stored_depth }
		.not_equal { depth != stored_depth }
	}
}

fn soft_clamp01(v f32) f32 {
	if v < 0.0 {
		return 0.0
	}
	if v > 1.0 {
		return 1.0
	}
	return v
}

// soft_unorm8 returns `v` clamped between 0.0 - 1.0 as a byte (round to nearest like a GPU unorm8 store).
fn soft_unorm8(v f32) u8 {
	return u8((soft_clamp01(v) * 255.0) + 0.5)
}

fn soft_edge_f(ax f32, ay f32, bx f32, by f32, px f32, py f32) f32 {
	return ((bx - ax) * (py - ay)) - ((by - ay) * (px - ax))
}

fn soft_min3f(a f32, b f32, c f32) f32 {
	smallest := a
	if b < smallest {
		smallest = b
	}
	if c < smallest {
		smallest = c
	}
	return smallest
}

fn soft_max3f(a f32, b f32, c f32) f32 {
	largest := a
	if b > largest {
		largest = b
	}
	if c > largest {
		largest = c
	}
	return largest
}

// soft_draw_line_aa draws a Wu style antialiased line in current color.
fn (c &Context) soft_draw_line_aa(slot &ImageSlot, x0 int, y0 int, x1 int, y1 int) {
	is_steep :: soft_iabs(y1 - y0) > soft_iabs(x1 - x0)
	// walk along the major axis, from left to right
	start_x := f32(x0)
	start_y := f32(y0)
	end_x := f32(x1)
	end_y := f32(y1)
	if is_steep {
		start_x = f32(y0)
		start_y = f32(x0)
		end_x = f32(y1)
		end_y = f32(x1)
	}
	if start_x > end_x {
		swap_x :: start_x
		start_x = end_x
		end_x = swap_x
		swap_y :: start_y
		start_y = end_y
		end_y = swap_y
	}
	dx :: end_x - start_x
	dy :: end_y - start_y
	gradient := f32(1.0)
	if dx != 0.0 {
		gradient = dy / dx
	}
	y := start_y
	last_x :: int(end_x)
	for x := int(start_x); x <= last_x; x++ {
		pixel_y :: int(soft_floor_f(y))
		y_fract :: y - f32(pixel_y)
		c.soft_plot_aa(slot, is_steep, x, pixel_y, 1.0 - y_fract)
		c.soft_plot_aa(slot, is_steep, x, pixel_y + 1, y_fract)
		y += gradient
	}
}

// soft_plot_aa writes the current color with `alpha_scale` times its alpha at line pixel (`x`, `y`), axis swapped if
// `is_steep`.
fn (c &Context) soft_plot_aa(slot &ImageSlot, is_steep bool, x int, y int, alpha_scale f32) {
	color :: c.state.color
	alpha :: u8(soft_clamp01(alpha_scale) * f32(color.a))
	if alpha == 0 {
		return
	}
	blended_color :: Color{
		r: color.r
		g: color.g
		b: color.b
		a: alpha
	}
	if is_steep {
		slot.set_pixel(c.state.scissor, y, x, blended_color)
		return
	}
	slot.set_pixel(c.state.scissor, x, y, blended_color)
}

// soft_fill_triangle_aa fills a triangle of any winding with alpha blended edge pixels.
fn (c &Context) soft_fill_triangle_aa(slot &ImageSlot, x0 int, y0 int, x1 int, y1 int, x2 int, y2 int) {
	color :: c.state.color
	fx0 :: f32(x0)
	fy0 :: f32(y0)
	fx1 :: f32(x1)
	fy1 :: f32(y1)
	fx2 :: f32(x2)
	fy2 :: f32(y2)
	area :: soft_edge_f(fx0, fy0, fx1, fy1, fx2, fy2)
	if area == 0.0 {
		return
	}
	winding_sign := f32(1.0)
	if area < 0.0 {
		winding_sign = -1.0
	}
	min_x := soft_min3(x0, x1, x2) - 1
	min_y := soft_min3(y0, y1, y2) - 1
	max_x := soft_max3(x0, x1, x2) + 1
	max_y := soft_max3(y0, y1, y2) + 1
	if min_x < 0 {
		min_x = 0
	}
	if min_y < 0 {
		min_y = 0
	}
	if max_x > slot.desc.width - 1 {
		max_x = slot.desc.width - 1
	}
	if max_y > slot.desc.height - 1 {
		max_y = slot.desc.height - 1
	}
	for py := min_y; py <= max_y; py++ {
		for px := min_x; px <= max_x; px++ {
			// alpha is the share of 4x4 subsamples inside the triangle
			inside_count := 0
			for subsample := 0; subsample < 16; subsample++ {
				sub_x :: f32(px) + ((f32(subsample % 4) + 0.5) / 4.0)
				sub_y :: f32(py) + ((f32(subsample / 4) + 0.5) / 4.0)
				edge0 :: winding_sign * soft_edge_f(fx1, fy1, fx2, fy2, sub_x, sub_y)
				edge1 :: winding_sign * soft_edge_f(fx2, fy2, fx0, fy0, sub_x, sub_y)
				edge2 :: winding_sign * soft_edge_f(fx0, fy0, fx1, fy1, sub_x, sub_y)
				if edge0 >= 0.0 && edge1 >= 0.0 && edge2 >= 0.0 {
					inside_count++
				}
			}
			if inside_count == 0 {
				continue
			}
			alpha :: u8((f32(inside_count) / 16.0) * f32(color.a))
			slot.set_pixel(c.state.scissor, px, py, Color{
				r: color.r
				g: color.g
				b: color.b
				a: alpha
			})
		}
	}
}

fn soft_iabs(v int) int {
	if v < 0 {
		return -v
	}
	return v
}

fn soft_floor_f(v f32) f32 {
	whole := int(v)
	if v < 0.0 && f32(whole) != v {
		whole--
	}
	return f32(whole)
}

// ShaderInputs is the input state of one WSL program invocation. `input0`, `input1`, `input2` are
// `v_color`, `v_uv`, `frag_coord` of fragment programs and `gid`, `img_size` of compute programs.
struct ShaderInputs {
	input0      SVec4
	input1      SVec4
	input2      SVec4
	tint        SVec4
	texture     &ImageSlot
	sampler     SamplerDesc
	has_texture bool
}

// soft_pipeline_program returns the compiled fragment program of the pipeline shader, or `nil` for the builtin shader.
fn (c &Context) soft_pipeline_program(pipeline &PipelineSlot) &ShaderProgram {
	slot := c.shader_slot(pipeline.shader) or { return nil }
	if !slot.program.valid {
		return nil
	}
	return &slot.program
}

// shader_run_program executes `program` with `inputs` and returns its `out_color` register clamped to 0-255.
fn shader_run_program(program &ShaderProgram, inputs &ShaderInputs, registers &[]SVec4) Color {
	for i := 0; i < program.instructions.len; i++ {
		instr :: program.instructions[i]
		if instr.op == .load_input {
			if instr.imm == 0 {
				registers[instr.dst] = inputs.input0
			} else if instr.imm == 1 {
				registers[instr.dst] = inputs.input1
			} else {
				registers[instr.dst] = inputs.input2
			}
			continue
		}
		if instr.op == .load_uniform {
			registers[instr.dst] = inputs.tint
			continue
		}
		if instr.op == .load_const {
			registers[instr.dst] = program.consts[instr.imm]
			continue
		}
		if instr.op == .sample {
			uv :: registers[instr.a]
			if inputs.has_texture {
				texel :: inputs.texture.sample(inputs.sampler, uv.x, uv.y)
				registers[instr.dst] = SVec4{
					x: texel.r
					y: texel.g
					z: texel.b
					w: texel.a
				}
			} else {
				registers[instr.dst] = SVec4{
					x: 1.0
					y: 1.0
					z: 1.0
					w: 1.0
				}
			}
			continue
		}
		if instr.op == .move {
			registers[instr.dst] = registers[instr.a]
			continue
		}
		if instr.op == .neg {
			operand :: registers[instr.a]
			registers[instr.dst] = SVec4{
				x: -operand.x
				y: -operand.y
				z: -operand.z
				w: -operand.w
			}
			continue
		}
		if instr.op == .swizzle {
			registers[instr.dst] = shader_swizzle(registers[instr.a], instr.imm)
			continue
		}
		if instr.op == .add || instr.op == .sub || instr.op == .mul || instr.op == .div {
			registers[instr.dst] = shader_arith(instr.op, registers[instr.a], registers[instr.b])
			continue
		}
		if instr.op == .builtin {
			arg1 :: if instr.b >= 0 { registers[instr.b] } else { SVec4{} }
			arg2 :: if instr.cc >= 0 { registers[instr.cc] } else { SVec4{} }
			arg3 :: if instr.dd >= 0 { registers[instr.dd] } else { SVec4{} }
			registers[instr.dst] = shader_builtin_eval(instr.imm, registers[instr.a], arg1, arg2, arg3)
			continue
		}
	}
	out_color :: registers[program.output_reg]
	return Color{
		r: soft_unorm8(out_color.x)
		g: soft_unorm8(out_color.y)
		b: soft_unorm8(out_color.z)
		a: soft_unorm8(out_color.w)
	}
}

fn shader_arith(op SOp, a SVec4, b SVec4) SVec4 {
	if op == .add {
		return SVec4{
			x: a.x + b.x
			y: a.y + b.y
			z: a.z + b.z
			w: a.w + b.w
		}
	}
	if op == .sub {
		return SVec4{
			x: a.x - b.x
			y: a.y - b.y
			z: a.z - b.z
			w: a.w - b.w
		}
	}
	if op == .mul {
		return SVec4{
			x: a.x * b.x
			y: a.y * b.y
			z: a.z * b.z
			w: a.w * b.w
		}
	}
	return SVec4{
		x: shader_safe_div(a.x, b.x)
		y: shader_safe_div(a.y, b.y)
		z: shader_safe_div(a.z, b.z)
		w: shader_safe_div(a.w, b.w)
	}
}

// shader_safe_div returns `a / b`, or `0` for a zero divisor.
fn shader_safe_div(a f32, b f32) f32 {
	if b == 0.0 {
		return 0.0
	}
	return a / b
}

// shader_swizzle returns `vec` swizzled by `pattern`, packed as 4 lanes of 3 bits and a broadcast flag at bit 12.
fn shader_swizzle(vec SVec4, pattern int) SVec4 {
	is_broadcast :: ((pattern >> 12) & 1) == 1
	if is_broadcast {
		lane_value :: shader_lane(vec, pattern & 7)
		return SVec4{
			x: lane_value
			y: lane_value
			z: lane_value
			w: lane_value
		}
	}
	return SVec4{
		x: shader_lane_or0(vec, pattern & 7)
		y: shader_lane_or0(vec, (pattern >> 3) & 7)
		z: shader_lane_or0(vec, (pattern >> 6) & 7)
		w: shader_lane_or0(vec, (pattern >> 9) & 7)
	}
}

fn shader_lane(vec SVec4, lane int) f32 {
	if lane == 0 {
		return vec.x
	}
	if lane == 1 {
		return vec.y
	}
	if lane == 2 {
		return vec.z
	}
	return vec.w
}

// shader_lane_or0 returns `lane` of `vec`, or `0` for the zero lane code 7.
fn shader_lane_or0(vec SVec4, lane int) f32 {
	if lane == 7 {
		return 0.0
	}
	return shader_lane(vec, lane)
}

fn shader_builtin_eval(builtin_id int, a SVec4, b SVec4, c SVec4, d SVec4) SVec4 {
	builtin :: SBuiltin(builtin_id)
	if builtin == .mix {
		return SVec4{
			x: a.x + ((b.x - a.x) * c.x)
			y: a.y + ((b.y - a.y) * c.y)
			z: a.z + ((b.z - a.z) * c.z)
			w: a.w + ((b.w - a.w) * c.w)
		}
	}
	if builtin == .clamp {
		return SVec4{
			x: shader_clampf(a.x, b.x, c.x)
			y: shader_clampf(a.y, b.y, c.y)
			z: shader_clampf(a.z, b.z, c.z)
			w: shader_clampf(a.w, b.w, c.w)
		}
	}
	if builtin == .fmin {
		return SVec4{
			x: shader_minf(a.x, b.x)
			y: shader_minf(a.y, b.y)
			z: shader_minf(a.z, b.z)
			w: shader_minf(a.w, b.w)
		}
	}
	if builtin == .fmax {
		return SVec4{
			x: shader_maxf(a.x, b.x)
			y: shader_maxf(a.y, b.y)
			z: shader_maxf(a.z, b.z)
			w: shader_maxf(a.w, b.w)
		}
	}
	if builtin == .dot {
		sum :: (a.x * b.x) + (a.y * b.y) + (a.z * b.z) + (a.w * b.w)
		return shader_broadcast(sum)
	}
	if builtin == .length {
		sum :: (a.x * a.x) + (a.y * a.y) + (a.z * a.z) + (a.w * a.w)
		return shader_broadcast(f32(math.sqrt(f64(sum))))
	}
	if builtin == .vec2 {
		return SVec4{
			x: a.x
			y: b.x
		}
	}
	if builtin == .vec3 {
		return SVec4{
			x: a.x
			y: b.x
			z: c.x
		}
	}
	if builtin == .vec4 {
		return SVec4{
			x: a.x
			y: b.x
			z: c.x
			w: d.x
		}
	}
	if builtin == .fscalar {
		return shader_broadcast(a.x)
	}
	return SVec4{
		x: shader_unary(builtin, a.x)
		y: shader_unary(builtin, a.y)
		z: shader_unary(builtin, a.z)
		w: shader_unary(builtin, a.w)
	}
}

fn shader_unary(builtin SBuiltin, v f32) f32 {
	if builtin == .fabs {
		if v < 0.0 {
			return -v
		}
		return v
	}
	if builtin == .fsqrt {
		if v <= 0.0 {
			return 0.0
		}
		return f32(math.sqrt(f64(v)))
	}
	if builtin == .ffloor {
		return soft_floor_f(v)
	}
	if builtin == .ffract {
		return v - soft_floor_f(v)
	}
	if builtin == .fsin {
		return f32(math.sin(f64(v)))
	}
	if builtin == .fcos {
		return f32(math.cos(f64(v)))
	}
	return v
}

fn shader_broadcast(v f32) SVec4 {
	return SVec4{
		x: v
		y: v
		z: v
		w: v
	}
}

fn shader_clampf(v f32, lo f32, hi f32) f32 {
	if v < lo {
		return lo
	}
	if v > hi {
		return hi
	}
	return v
}

fn shader_minf(a f32, b f32) f32 {
	if a < b {
		return a
	}
	return b
}

fn shader_maxf(a f32, b f32) f32 {
	if a > b {
		return a
	}
	return b
}

// backend_dispatch runs compute program `program` over all pixels of `slot`, storing each invocation's `out_color`.
// Input `gid` is the pixel coordinate, `img_size` the image size.
fn (c &Context) backend_dispatch(program &ShaderProgram, slot &ImageSlot) ! {
	width :: slot.desc.width
	height :: slot.desc.height
	registers := []SVec4{len: c_shader_max_regs, @allocator: c.allocator}
	pixels := slot.pixels
	for gid_y := 0; gid_y < height; gid_y++ {
		for gid_x := 0; gid_x < width; gid_x++ {
			inputs := ShaderInputs{
				input0: SVec4{
					x: f32(gid_x)
					y: f32(gid_y)
				}
				input1: SVec4{
					x: f32(width)
					y: f32(height)
				}
			}
			color :: shader_run_program(program, &inputs, &registers)
			offset :: ((gid_y * width) + gid_x) * 4
			pixels[offset] = color.r
			pixels[offset + 1] = color.g
			pixels[offset + 2] = color.b
			pixels[offset + 3] = color.a
		}
	}
	registers.free()
}
