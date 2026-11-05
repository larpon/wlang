$import gfx

fn px(buf []u8, x int, y int, ch int) int {
	return int(buf[(((y * 4) + x) * 4) + ch])
}

fn test_msaa() {
	gfx_context := gfx.new() or { panic(err.msg()) }

	gfx_context.make_image(width: 4, height: 4, sample_count: 3) or {
		img := gfx_context.make_image(width: 4, height: 4, sample_count: 4) or { panic(err.msg()) }
		buf := []u8{len: 4 * 4 * 4}

		verts := [
			f32(-1.0), -1.0, 1.0, 1.0, 1.0, 1.0,
			1.0, -1.0, 1.0, 1.0, 1.0, 1.0,
			-1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
		]
		vbuf := gfx_context.make_buffer(size: verts.len * 4, data: verts.data) or { panic(err.msg()) }
		shd :: gfx_context.make_shader() or { panic(err.msg()) }
		pip := gfx_context.make_pipeline(
			shader: shd
			layout: [gfx.pos2(), gfx.col4()]
		) or { panic(err.msg()) }
		gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
		gfx_context.apply_pipeline(pip)
		gfx_context.apply_bindings(vertex_buffer: vbuf)
		gfx_context.draw(0, 3)
		gfx_context.end_pass()
		gfx_context.commit()
		gfx_context.read_pixels(img, buf) or { panic(err.msg()) }

		assert px(buf, 0, 3, 0) == 255
		assert px(buf, 3, 0, 0) == 0
		edge :: px(buf, 1, 1, 0)
		assert edge > 60 && edge < 220
		edge2 :: px(buf, 2, 2, 0)
		assert edge2 > 60 && edge2 < 220

		gfx_context.begin_pass(target: img, clear_color: gfx.rgb(10, 20, 30)) or { panic(err.msg()) }
		gfx_context.set_color(gfx.rgb(200, 100, 50))
		gfx_context.fill_rect(0, 0, 2, 2)
		gfx_context.end_pass()
		gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
		assert px(buf, 0, 0, 0) == 200
		assert px(buf, 1, 1, 1) == 100
		assert px(buf, 3, 3, 0) == 10
		assert px(buf, 3, 3, 2) == 30

		buf.free()
		verts.free()
		gfx_context.free()
		return
	}
	panic('make_image with sample_count 3 must fail')
}
