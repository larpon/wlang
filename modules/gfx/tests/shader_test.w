$import gfx

fn px(buf []u8, x int, y int, ch int) int {
	return int(buf[(((y * 8) + x) * 4) + ch])
}

fn test_shader() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	img := gfx_context.make_image(width: 8, height: 8) or { panic(err.msg()) }
	buf := []u8{len: 8 * 8 * 4}

	verts :: [
		f32(-1.0), -1.0, 1.0, 1.0, 1.0, 1.0,
		1.0, -1.0, 1.0, 1.0, 1.0, 1.0,
		-1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
		1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
	]
	indices :: [u16(0), 1, 2, 2, 1, 3]
	vbuf := gfx_context.make_buffer(size: verts.len * 4, data: verts.data) or { panic(err.msg()) }
	ibuf := gfx_context.make_buffer(usage: .index, size: indices.len * 2, data: indices.data) or {
		panic(err.msg())
	}

	blue := gfx_context.make_shader(source: 'fragment { out_color = vec4(0.0, 0.0, 1.0, 1.0); }') or {
		panic(err.msg())
	}
	pip := gfx_context.make_pipeline(shader: blue, layout: [gfx.pos2(), gfx.col4()]) or { panic(err.msg()) }
	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.apply_pipeline(pip)
	gfx_context.apply_bindings(vertex_buffer: vbuf, index_buffer: ibuf)
	gfx_context.draw(0, 6)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert px(buf, 4, 4, 2) == 255
	assert px(buf, 4, 4, 0) == 0

	shd2 := gfx_context.make_shader(
		source: 'fragment {
			base = v_color * tint;
			out_color = vec4(base.r, base.g, clamp(base.b, 0.0, 0.5), 1.0);
		}'
	) or { panic(err.msg()) }
	pip2 := gfx_context.make_pipeline(shader: shd2, layout: [gfx.pos2(), gfx.col4()]) or { panic(err.msg()) }
	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.apply_pipeline(pip2)
	gfx_context.apply_bindings(vertex_buffer: vbuf, index_buffer: ibuf)
	gfx_context.apply_uniforms(mvp: gfx.mat4_identity(), tint: gfx.rgb(255, 255, 255))
	gfx_context.draw(0, 6)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	// white vertex * white tint = white, but blue is clamped to 0.5 -> ~127
	assert px(buf, 4, 4, 0) == 255
	assert px(buf, 4, 4, 1) == 255
	b :: px(buf, 4, 4, 2)
	assert b > 120 && b < 135

	gfx_context.make_shader(source: 'fragment { out_color = nope(v_color); }') or {
		gfx_context.destroy_shader(blue)
		gfx_context.destroy_shader(shd2)
		buf.free()
		gfx_context.free()
		return
	}
	panic('bad shader must fail')
}
