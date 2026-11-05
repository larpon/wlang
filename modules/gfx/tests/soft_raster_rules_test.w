$import gfx
$import mem.leak

c_target_size :: 8

fn pixel_at(pixels []u8, x int, y int) gfx.Color {
	offset :: ((y * c_target_size) + x) * 4
	return gfx.Color{
		r: pixels[offset]
		g: pixels[offset + 1]
		b: pixels[offset + 2]
		a: pixels[offset + 3]
	}
}

struct QuadPipeline {
	vertex_buffer gfx.Buffer
	index_buffer  gfx.Buffer
	shader        gfx.Shader
	pipeline      gfx.Pipeline
}

fn make_quad_pipeline(gfx_context &gfx.Context, z f32, color gfx.Color) !QuadPipeline {
	r :: f32(color.r) / 255.0
	g :: f32(color.g) / 255.0
	b :: f32(color.b) / 255.0
	a :: f32(color.a) / 255.0
	vertices := [
		f32(-1.0), -1.0, z, r, g, b, a,
		1.0, -1.0, z, r, g, b, a,
		-1.0, 1.0, z, r, g, b, a,
		1.0, 1.0, z, r, g, b, a,
	]
	indices := [u16(0), 1, 2, 2, 1, 3]
	defer {
		vertices.free()
		indices.free()
	}
	shader :: gfx_context.make_shader()!
	return QuadPipeline{
		vertex_buffer: gfx_context.make_buffer(size: vertices.len * 4, data: vertices.data)!
		index_buffer:  gfx_context.make_buffer(usage: .index, size: indices.len * 2, data: indices.data)!
		shader:        shader
		pipeline:      gfx_context.make_pipeline(
			shader:        shader
			layout:        [gfx.pos3(), gfx.col4()]
			depth_write:   true
			depth_compare: .less_equal
		)!
	}
}

fn (quad &QuadPipeline) draw(gfx_context &gfx.Context) {
	gfx_context.apply_pipeline(quad.pipeline)
	gfx_context.apply_bindings(vertex_buffer: quad.vertex_buffer, index_buffer: quad.index_buffer)
	gfx_context.apply_uniforms(mvp: gfx.mat4_identity())
	gfx_context.draw(0, 6)
}

fn test_scissor_clips_msaa_triangles() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	target := gfx_context.make_image(width: c_target_size, height: c_target_size, sample_count: 4) or { panic(err.msg()) }
	white_quad := make_quad_pipeline(gfx_context, 0.0, gfx.rgb(255, 255, 255)) or { panic(err.msg()) }
	gfx_context.begin_pass(target: target, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.apply_scissor(2, 2, 4, 4)
	white_quad.draw(gfx_context)
	gfx_context.end_pass()
	pixels := []u8{len: c_target_size * c_target_size * 4}
	gfx_context.read_pixels(target, pixels) or { panic(err.msg()) }
	assert pixel_at(pixels, 3, 3) == gfx.rgb(255, 255, 255)
	assert pixel_at(pixels, 0, 0) == gfx.rgb(0, 0, 0)
	assert pixel_at(pixels, 7, 7) == gfx.rgb(0, 0, 0)
	pixels.free()
	gfx_context.free()
}

fn test_scissor_keeps_depth_outside() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	target := gfx_context.make_image(width: c_target_size, height: c_target_size) or { panic(err.msg()) }
	near_quad := make_quad_pipeline(gfx_context, 0.0, gfx.rgb(255, 0, 0)) or { panic(err.msg()) }
	far_quad := make_quad_pipeline(gfx_context, 0.5, gfx.rgb(0, 0, 255)) or { panic(err.msg()) }
	gfx_context.begin_pass(target: target, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.push_state() or { panic(err.msg()) }
	gfx_context.apply_scissor(2, 2, 4, 4)
	near_quad.draw(gfx_context)
	gfx_context.pop_state() or { panic(err.msg()) }
	far_quad.draw(gfx_context)
	gfx_context.end_pass()
	pixels := []u8{len: c_target_size * c_target_size * 4}
	gfx_context.read_pixels(target, pixels) or { panic(err.msg()) }
	assert pixel_at(pixels, 3, 3) == gfx.rgb(255, 0, 0)
	assert pixel_at(pixels, 0, 0) == gfx.rgb(0, 0, 255)
	pixels.free()
	gfx_context.free()
}

fn test_shared_edge_is_drawn_once() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	target := gfx_context.make_image(width: c_target_size, height: c_target_size) or { panic(err.msg()) }
	translucent_quad := make_quad_pipeline(gfx_context, 0.0, gfx.rgba(255, 255, 255, 128)) or { panic(err.msg()) }
	gfx_context.begin_pass(target: target, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	translucent_quad.draw(gfx_context)
	gfx_context.end_pass()
	pixels := []u8{len: c_target_size * c_target_size * 4}
	gfx_context.read_pixels(target, pixels) or { panic(err.msg()) }
	// the pixel centers of the diagonal lie exactly on the edge both triangles share
	off_diagonal :: pixel_at(pixels, 1, 0)
	assert off_diagonal.r > 0
	for i := 0; i < c_target_size; i++ {
		assert pixel_at(pixels, i, i) == off_diagonal
	}
	pixels.free()
	gfx_context.free()
}

fn test_frag_coord_is_the_pixel_index() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	target := gfx_context.make_image(width: c_target_size, height: c_target_size) or { panic(err.msg()) }
	quad :: make_quad_pipeline(gfx_context, 0.0, gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.destroy_pipeline(quad.pipeline)
	shader := gfx_context.make_shader(source: 'fragment { out_color = vec4(frag_coord.x / 8.0, 0.0, 0.0, 1.0); }') or {
		panic(err.msg())
	}
	pipeline := gfx_context.make_pipeline(shader: shader, layout: [gfx.pos3(), gfx.col4()]) or { panic(err.msg()) }
	gfx_context.begin_pass(target: target, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.apply_pipeline(pipeline)
	gfx_context.apply_bindings(vertex_buffer: quad.vertex_buffer, index_buffer: quad.index_buffer)
	gfx_context.apply_uniforms(mvp: gfx.mat4_identity())
	gfx_context.draw(0, 6)
	gfx_context.end_pass()
	pixels := []u8{len: c_target_size * c_target_size * 4}
	gfx_context.read_pixels(target, pixels) or { panic(err.msg()) }
	assert pixel_at(pixels, 0, 0).r == 0
	// 4 / 8 of 255, a GPU rounds the half up
	assert pixel_at(pixels, 4, 0).r in [u8(127), 128]
	pixels.free()
	gfx_context.free()
}

fn test_shader_compile_frees_its_identifiers() {
	leak_allocator := leak.make_allocator()
	gfx_context := gfx.new(allocator: leak_allocator.allocator()) or { panic(err.msg()) }
	shader := gfx_context.make_shader(source: 'fragment { tinted = v_color * tint; out_color = tinted * 0.5; }') or {
		panic(err.msg())
	}
	gfx_context.destroy_shader(shader)
	gfx_context.free()
	assert leak_allocator.ok(), leak_allocator.summary(context.temp_allocator)
}

fn test_number_literal_with_two_dots_is_an_error() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	is_compiled := true
	gfx_context.make_shader(source: 'fragment { out_color = v_color * 1.2.3; }') or { is_compiled = false }
	assert !is_compiled
	gfx_context.free()
}
