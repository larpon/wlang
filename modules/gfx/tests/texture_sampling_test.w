$import gfx

fn px(buf []u8, x int, y int, ch int) int {
	return int(buf[(((y * 8) + x) * 4) + ch])
}

fn test_texture_sampling() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	img := gfx_context.make_image(width: 8, height: 8) or { panic(err.msg()) }
	buf := []u8{len: 8 * 8 * 4}

	tex := gfx_context.make_image(width: 2, height: 2, usage: .dynamic) or { panic(err.msg()) }
	texels := [u8(255), 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255]
	gfx_context.update_image(tex, texels) or { panic(err.msg()) }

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
	shd :: gfx_context.make_shader() or { panic(err.msg()) }
	pip := gfx_context.make_pipeline(
		shader: shd
		layout: [gfx.pos2(), gfx.uv2()]
	) or { panic(err.msg()) }

	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.apply_pipeline(pip)
	gfx_context.apply_bindings(vertex_buffer: vbuf, index_buffer: ibuf, image: tex)
	gfx_context.draw(0, 6)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert px(buf, 1, 1, 0) > 250
	assert px(buf, 1, 1, 1) < 5
	assert px(buf, 6, 1, 1) > 250
	assert px(buf, 1, 6, 2) > 250
	assert px(buf, 6, 6, 0) > 250
	assert px(buf, 6, 6, 1) > 250

	smp := gfx_context.make_sampler(mag_filter: .linear) or { panic(err.msg()) }
	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.apply_pipeline(pip)
	gfx_context.apply_bindings(vertex_buffer: vbuf, index_buffer: ibuf, image: tex, sampler: smp)
	gfx_context.draw(0, 6)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	mid :: px(buf, 4, 4, 0)
	assert mid > 110 && mid < 160

	verts2 := [
		f32(-1.0), -1.0, 0.0, 2.0,
		1.0, -1.0, 2.0, 2.0,
		-1.0, 1.0, 0.0, 0.0,
		1.0, 1.0, 2.0, 0.0,
	]
	gfx_context.update_buffer(vbuf, verts2.data, verts2.len * 4) or { panic(err.msg()) }
	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.apply_pipeline(pip)
	gfx_context.apply_bindings(vertex_buffer: vbuf, index_buffer: ibuf, image: tex)
	gfx_context.draw(0, 6)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert px(buf, 1, 1, 0) > 250
	assert px(buf, 5, 1, 0) > 250
	assert px(buf, 3, 1, 1) > 250

	clamp := gfx_context.make_sampler(wrap_u: .clamp_to_edge, wrap_v: .clamp_to_edge) or {
		panic(err.msg())
	}
	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.apply_pipeline(pip)
	gfx_context.apply_bindings(vertex_buffer: vbuf, index_buffer: ibuf, image: tex, sampler: clamp)
	gfx_context.draw(0, 6)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert px(buf, 5, 1, 1) > 250
	assert px(buf, 5, 6, 0) > 250
	assert px(buf, 5, 6, 1) > 250

	buf.free()
	verts.free()
	verts2.free()
	indices.free()
	texels.free()
	gfx_context.free()
}
