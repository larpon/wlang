$import gfx

fn px(buf []u8, x int, y int, ch int) int {
	return int(buf[(((y * 8) + x) * 4) + ch])
}

fn quad(z f32, r f32, g f32, b f32) []f32 {
	return [
		f32(-1.0), -1.0, z, r, g, b, 1.0,
		1.0, -1.0, z, r, g, b, 1.0,
		-1.0, 1.0, z, r, g, b, 1.0,
		1.0, 1.0, z, r, g, b, 1.0,
	]
}

fn test_depth_buffer() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	img := gfx_context.make_image(width: 8, height: 8) or { panic(err.msg()) }
	buf := []u8{len: 8 * 8 * 4}

	near := quad(f32(0.25), 0.0, 1.0, 0.0)
	far := quad(f32(0.75), 1.0, 0.0, 0.0)
	indices := [u16(0), 1, 2, 2, 1, 3]
	vnear := gfx_context.make_buffer(size: near.len * 4, data: near.data) or { panic(err.msg()) }
	vfar := gfx_context.make_buffer(size: far.len * 4, data: far.data) or { panic(err.msg()) }
	ibuf := gfx_context.make_buffer(usage: .index, size: indices.len * 2, data: indices.data) or {
		panic(err.msg())
	}
	shd := gfx_context.make_shader() or { panic(err.msg()) }
	pip := gfx_context.make_pipeline(
		shader:        shd
		layout:        [gfx.pos3(), gfx.col4()]
		depth_write:   true
		depth_compare: .less_equal
	) or { panic(err.msg()) }

	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 40)) or { panic(err.msg()) }
	gfx_context.apply_pipeline(pip)
	gfx_context.apply_bindings(vertex_buffer: vnear, index_buffer: ibuf)
	gfx_context.apply_uniforms(mvp: gfx.mat4_identity())
	gfx_context.draw(0, 6)
	gfx_context.apply_bindings(vertex_buffer: vfar, index_buffer: ibuf)
	gfx_context.draw(0, 6)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert px(buf, 4, 4, 1) > 250
	assert px(buf, 4, 4, 0) < 5

	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 40)) or { panic(err.msg()) }
	gfx_context.apply_pipeline(pip)
	gfx_context.apply_bindings(vertex_buffer: vfar, index_buffer: ibuf)
	gfx_context.apply_uniforms(mvp: gfx.mat4_identity())
	gfx_context.draw(0, 6)
	gfx_context.apply_bindings(vertex_buffer: vnear, index_buffer: ibuf)
	gfx_context.draw(0, 6)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert px(buf, 4, 4, 1) > 250
	assert px(buf, 4, 4, 0) < 5

	buf.free()
	near.free()
	far.free()
	indices.free()
	gfx_context.destroy_pipeline(pip)
	gfx_context.destroy_shader(shd)
	gfx_context.destroy_buffer(ibuf)
	gfx_context.destroy_buffer(vfar)
	gfx_context.destroy_buffer(vnear)
	gfx_context.destroy_image(img)
	gfx_context.free()
}

fn test_depth_outside_0_1_is_clipped() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	img := gfx_context.make_image(width: 8, height: 8) or { panic(err.msg()) }
	buf := []u8{len: 8 * 8 * 4}
	before_near := quad(f32(-0.5), 1.0, 0.0, 0.0)
	beyond_far := quad(f32(1.5), 0.0, 1.0, 0.0)
	indices := [u16(0), 1, 2, 2, 1, 3]
	vbefore := gfx_context.make_buffer(size: before_near.len * 4, data: before_near.data) or { panic(err.msg()) }
	vbeyond := gfx_context.make_buffer(size: beyond_far.len * 4, data: beyond_far.data) or { panic(err.msg()) }
	ibuf := gfx_context.make_buffer(usage: .index, size: indices.len * 2, data: indices.data) or {
		panic(err.msg())
	}
	shd := gfx_context.make_shader() or { panic(err.msg()) }
	pip := gfx_context.make_pipeline(shader: shd, layout: [gfx.pos3(), gfx.col4()]) or { panic(err.msg()) }

	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 40)) or { panic(err.msg()) }
	gfx_context.apply_pipeline(pip)
	gfx_context.apply_uniforms(mvp: gfx.mat4_identity())
	gfx_context.apply_bindings(vertex_buffer: vbefore, index_buffer: ibuf)
	gfx_context.draw(0, 6)
	gfx_context.apply_bindings(vertex_buffer: vbeyond, index_buffer: ibuf)
	gfx_context.draw(0, 6)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert px(buf, 4, 4, 0) < 5
	assert px(buf, 4, 4, 1) < 5
	assert px(buf, 4, 4, 2) == 40

	buf.free()
	before_near.free()
	beyond_far.free()
	indices.free()
	gfx_context.destroy_pipeline(pip)
	gfx_context.destroy_shader(shd)
	gfx_context.destroy_buffer(ibuf)
	gfx_context.destroy_buffer(vbeyond)
	gfx_context.destroy_buffer(vbefore)
	gfx_context.destroy_image(img)
	gfx_context.free()
}
