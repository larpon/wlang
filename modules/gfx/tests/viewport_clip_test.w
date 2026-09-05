$import gfx

fn px(buf []u8, x int, y int, ch int) int {
	return int(buf[(((y * 8) + x) * 4) + ch])
}

fn test_viewport_clip() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	img := gfx_context.make_image(width: 8, height: 8) or { panic(err.msg()) }
	buf := []u8{len: 8 * 8 * 4}

	verts := [
		f32(-1.0), -1.0, 1.0, 1.0, 1.0, 1.0,
		1.0, -1.0, 1.0, 1.0, 1.0, 1.0,
		-1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
		1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
	]
	indices := [u16(0), 1, 2, 2, 1, 3]
	vbuf := gfx_context.make_buffer(size: verts.len * 4, data: verts.data) or { panic(err.msg()) }
	ibuf := gfx_context.make_buffer(usage: .index, size: indices.len * 2, data: indices.data) or {
		panic(err.msg())
	}
	shd := gfx_context.make_shader() or { panic(err.msg()) }
	pip := gfx_context.make_pipeline(
		shader: shd
		layout: [gfx.pos2(), gfx.col4()]
	) or { panic(err.msg()) }

	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.apply_pipeline(pip)
	gfx_context.apply_bindings(vertex_buffer: vbuf, index_buffer: ibuf)
	gfx_context.apply_viewport(0, 0, 4, 4)
	gfx_context.draw(0, 6)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert px(buf, 0, 0, 0) > 250
	assert px(buf, 3, 3, 0) > 250
	assert px(buf, 4, 4, 0) == 0
	assert px(buf, 4, 0, 0) == 0
	assert px(buf, 0, 4, 0) == 0

	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.push_state() or { panic(err.msg()) }
	gfx_context.apply_scissor(2, 2, 4, 4)
	assert gfx_context.scissor().w == 4 && gfx_context.scissor().x == 2
	gfx_context.set_color(gfx.rgb(255, 255, 255))
	gfx_context.fill_rect(0, 0, 8, 8)
	gfx_context.pop_state() or { panic(err.msg()) }
	assert gfx_context.scissor().w == 0
	gfx_context.draw_point(0, 0)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert px(buf, 2, 2, 0) == 255
	assert px(buf, 5, 5, 0) == 255
	assert px(buf, 1, 2, 0) == 0
	assert px(buf, 6, 6, 0) == 0
	assert px(buf, 0, 0, 0) == 255

	tri := [
		f32(-2.0), -1.0, -2.0, 1.0, 0.0, 0.0, 1.0,
		2.0, -1.0, -2.0, 1.0, 0.0, 0.0, 1.0,
		0.0, 1.0, 1.0, 1.0, 0.0, 0.0, 1.0,
	]
	tbuf := gfx_context.make_buffer(size: tri.len * 4, data: tri.data) or { panic(err.msg()) }
	pip3 := gfx_context.make_pipeline(
		shader: shd
		layout: [gfx.pos3(), gfx.col4()]
	) or { panic(err.msg()) }
	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.apply_pipeline(pip3)
	gfx_context.apply_bindings(vertex_buffer: tbuf)
	gfx_context.apply_uniforms(mvp: gfx.mat4_perspective(f32(1.5707963268), f32(1.0), f32(0.1), f32(10.0)))
	gfx_context.draw(0, 3)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert px(buf, 4, 4, 0) > 250
	assert px(buf, 4, 0, 0) > 250
	assert px(buf, 4, 7, 0) == 0
	assert px(buf, 0, 7, 0) == 0

	beyond := [
		f32(-2.0), -1.0, -15.0, 1.0, 1.0, 1.0, 1.0,
		2.0, -1.0, -15.0, 1.0, 1.0, 1.0, 1.0,
		0.0, 1.0, -15.0, 1.0, 1.0, 1.0, 1.0,
	]
	bbuf := gfx_context.make_buffer(size: beyond.len * 4, data: beyond.data) or { panic(err.msg()) }
	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.apply_pipeline(pip3)
	gfx_context.apply_bindings(vertex_buffer: bbuf)
	gfx_context.apply_uniforms(mvp: gfx.mat4_perspective(f32(1.5707963268), f32(1.0), f32(0.1), f32(10.0)))
	gfx_context.draw(0, 3)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	sum := 0
	for i := 0; i < buf.len; i += 4 {
		sum += int(buf[i])
	}
	assert sum == 0

	crossing := [
		f32(-2.0), -1.0, -5.0, 1.0, 1.0, 1.0, 1.0,
		2.0, -1.0, -5.0, 1.0, 1.0, 1.0, 1.0,
		0.0, 1.0, -20.0, 1.0, 1.0, 1.0, 1.0,
	]
	gfx_context.update_buffer(bbuf, crossing.data, crossing.len * 4) or { panic(err.msg()) }
	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.apply_pipeline(pip3)
	gfx_context.apply_bindings(vertex_buffer: bbuf)
	gfx_context.apply_uniforms(mvp: gfx.mat4_perspective(f32(1.5707963268), f32(1.0), f32(0.1), f32(10.0)))
	gfx_context.draw(0, 3)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert px(buf, 4, 4, 0) > 0

	buf.free()
	verts.free()
	indices.free()
	tri.free()
	beyond.free()
	crossing.free()
	gfx_context.free()
}
