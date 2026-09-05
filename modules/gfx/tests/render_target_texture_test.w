$import gfx

fn px(buf []u8, x int, y int, ch int) int {
	return int(buf[(((y * 8) + x) * 4) + ch])
}

fn test_render_target_texture() {
	gfx_context := gfx.new() or { panic(err.msg()) }

	tex := gfx_context.make_image(width: 4, height: 4) or { panic(err.msg()) }
	gfx_context.begin_pass(target: tex, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.set_color(gfx.rgb(255, 0, 0))
	gfx_context.fill_rect(0, 0, 2, 2)
	gfx_context.set_color(gfx.rgb(0, 255, 0))
	gfx_context.fill_rect(2, 0, 2, 2)
	gfx_context.end_pass()

	tbuf := []u8{len: 4 * 4 * 4}
	gfx_context.read_pixels(tex, tbuf) or { panic(err.msg()) }
	assert int(tbuf[0]) > 250
	assert int(tbuf[1]) < 5
	assert int(tbuf[(3 * 4) + 1]) > 250
	assert int(tbuf[(12 * 4) + 1]) < 5

	verts := [
		f32(-1.0), -1.0, 0.0, 1.0,
		1.0, -1.0, 1.0, 1.0,
		-1.0, 1.0, 0.0, 0.0,
		1.0, 1.0, 1.0, 0.0,
	]
	indices := [u16(0), 1, 2, 2, 1, 3]
	vbuf := gfx_context.make_buffer(size: verts.len * 4, data: verts.data) or { panic(err.msg()) }
	ibuf := gfx_context.make_buffer(usage: .index, size: indices.len * 2, data: indices.data) or {
		panic(err.msg())
	}
	shd := gfx_context.make_shader() or { panic(err.msg()) }
	pip := gfx_context.make_pipeline(shader: shd, layout: [gfx.pos2(), gfx.uv2()]) or { panic(err.msg()) }

	img := gfx_context.make_image(width: 8, height: 8) or { panic(err.msg()) }
	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 255)) or { panic(err.msg()) }
	gfx_context.apply_pipeline(pip)
	gfx_context.apply_bindings(vertex_buffer: vbuf, index_buffer: ibuf, image: tex)
	gfx_context.draw(0, 6)
	gfx_context.end_pass()

	buf := []u8{len: 8 * 8 * 4}
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert px(buf, 1, 1, 0) > 250
	assert px(buf, 1, 1, 1) < 5
	assert px(buf, 6, 1, 1) > 250
	assert px(buf, 6, 1, 0) < 5
	assert px(buf, 1, 6, 0) < 5
	assert px(buf, 1, 6, 1) < 5
	assert px(buf, 6, 6, 1) < 5

	buf.free()
	tbuf.free()
	verts.free()
	indices.free()
	gfx_context.destroy_pipeline(pip)
	gfx_context.destroy_shader(shd)
	gfx_context.destroy_buffer(ibuf)
	gfx_context.destroy_buffer(vbuf)
	gfx_context.destroy_image(img)
	gfx_context.destroy_image(tex)
	gfx_context.free()
}
