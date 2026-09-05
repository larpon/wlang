$import gfx

fn px(buf []u8, x int, y int, ch int) int {
	return int(buf[(((y * 8) + x) * 4) + ch])
}

fn test_pipeline_draw() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	img := gfx_context.make_image(width: 8, height: 8) or { panic(err.msg()) }
	buf := []u8{len: 8 * 8 * 4}

	verts := [
		f32(-1.0), -1.0, 1.0, 0.0, 0.0, 1.0,
		1.0, -1.0, 0.0, 1.0, 0.0, 1.0,
		-1.0, 1.0, 1.0, 0.0, 0.0, 1.0,
		1.0, 1.0, 0.0, 1.0, 0.0, 1.0,
	]

	// x y r g b a
	indices := [u16(0), 1, 2, 2, 1, 3]
	vbuf := gfx_context.make_buffer(size: verts.len * 4, data: verts.data) or { panic(err.msg()) }
	ibuf := gfx_context.make_buffer(usage: .index, size: indices.len * 2, data: indices.data) or {
		panic(err.msg())
	}
	shd := gfx_context.make_shader() or { panic(err.msg()) }
	pip := gfx_context.make_pipeline(
		shader:        shd
		layout:        [gfx.pos2(), gfx.col4()]
		depth_write:   true
		depth_compare: .less_equal
	) or { panic(err.msg()) }

	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.apply_pipeline(pip)
	gfx_context.apply_bindings(vertex_buffer: vbuf, index_buffer: ibuf)
	gfx_context.draw(0, 6)
	gfx_context.end_pass()
	gfx_context.commit()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }

	assert px(buf, 0, 0, 0) > 200
	assert px(buf, 0, 0, 1) < 55
	assert px(buf, 7, 7, 1) > 200
	assert px(buf, 7, 7, 0) < 55
	assert px(buf, 0, 7, 3) > 250
	mid_r :: px(buf, 4, 4, 0)
	assert mid_r > 80 && mid_r < 175

	base := [
		f32(-1.0), -1.0, 0.5, 1.0, 0.0, 0.0, 1.0,
		1.0, -1.0, 0.5, 0.0, 1.0, 0.0, 1.0,
		-1.0, 1.0, 0.5, 1.0, 0.0, 0.0, 1.0,
		1.0, 1.0, 0.5, 0.0, 1.0, 0.0, 1.0,
	]
	nearer := [
		f32(-1.0), -1.0, 0.25, 0.0, 0.0, 1.0, 1.0,
		1.0, -1.0, 0.25, 0.0, 0.0, 1.0, 1.0,
		-1.0, 1.0, 0.25, 0.0, 0.0, 1.0, 1.0,
	]

	// x y z r g b a
	nbuf := gfx_context.make_buffer(size: nearer.len * 4, data: nearer.data) or { panic(err.msg()) }
	bbuf := gfx_context.make_buffer(size: base.len * 4, data: base.data) or { panic(err.msg()) }
	pip3 := gfx_context.make_pipeline(
		shader:        shd
		layout:        [gfx.pos3(), gfx.col4()]
		depth_write:   true
		depth_compare: .less_equal
	) or { panic(err.msg()) }
	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.apply_pipeline(pip3)
	gfx_context.apply_bindings(vertex_buffer: bbuf, index_buffer: ibuf)
	gfx_context.draw(0, 6)
	gfx_context.apply_bindings(vertex_buffer: nbuf)
	gfx_context.draw(0, 3)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert px(buf, 0, 6, 2) > 250
	assert px(buf, 7, 0, 2) < 55
	assert px(buf, 7, 0, 1) > 200

	farther := [
		f32(-1.0), -1.0, 0.75, 1.0, 1.0, 1.0, 1.0,
		1.0, -1.0, 0.75, 1.0, 1.0, 1.0, 1.0,
		-1.0, 1.0, 0.75, 1.0, 1.0, 1.0, 1.0,
	]
	gfx_context.update_buffer(nbuf, farther.data, farther.len * 4) or { panic(err.msg()) }
	gfx_context.begin_pass(target: img, load: .load) or { panic(err.msg()) }
	gfx_context.apply_pipeline(pip3)
	gfx_context.apply_bindings(vertex_buffer: nbuf)
	gfx_context.draw(0, 3)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert px(buf, 0, 6, 2) > 250

	gfx_context.destroy_buffer(vbuf)
	gfx_context.destroy_buffer(ibuf)
	gfx_context.destroy_buffer(nbuf)
	gfx_context.destroy_buffer(bbuf)
	gfx_context.destroy_pipeline(pip)
	gfx_context.destroy_pipeline(pip3)
	gfx_context.destroy_shader(shd)
	buf.free()
	verts.free()
	indices.free()
	nearer.free()
	base.free()
	farther.free()
	gfx_context.free()
}
