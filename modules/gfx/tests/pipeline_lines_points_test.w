$import gfx

fn px(buf []u8, x int, y int, ch int) int {
	return int(buf[(((y * 8) + x) * 4) + ch])
}

fn test_pipeline_lines_points() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	img := gfx_context.make_image(width: 8, height: 8) or { panic(err.msg()) }
	buf := []u8{len: 8 * 8 * 4}
	shd := gfx_context.make_shader() or { panic(err.msg()) }

	line_verts := [
		f32(-1.5), 0.375, 1.0, 0.0, 0.0, 1.0,
		1.5, 0.375, 1.0, 0.0, 0.0, 1.0,
		0.375, -1.5, 0.0, 1.0, 0.0, 1.0,
		0.375, 1.5, 0.0, 1.0, 0.0, 1.0,
	]

	// x y r g b a
	line_buf := gfx_context.make_buffer(size: line_verts.len * 4, data: line_verts.data) or { panic(err.msg()) }
	line_pip := gfx_context.make_pipeline(
		shader:    shd
		layout:    [gfx.pos2(), gfx.col4()]
		primitive: .lines
	) or { panic(err.msg()) }
	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.apply_pipeline(line_pip)
	gfx_context.apply_bindings(vertex_buffer: line_buf)
	gfx_context.draw(0, 4)
	gfx_context.end_pass()
	gfx_context.commit()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	for x := 0; x < 8; x++ {
		if x != 5 {
			assert px(buf, x, 2, 0) == 255
			assert px(buf, x, 2, 1) == 0
		}
		assert px(buf, x, 1, 0) == 0
		assert px(buf, x, 3, 0) == 0
	}
	for y := 0; y < 8; y++ {
		assert px(buf, 5, y, 1) == 255
		assert px(buf, 5, y, 0) == 0
		assert px(buf, 4, y, 1) == 0
		assert px(buf, 6, y, 1) == 0
	}

	point_verts := [
		f32(-0.625), -0.625, 0.0, 0.0, 1.0, 1.0,
		0.625, 0.625, 0.0, 0.0, 1.0, 1.0,
	]

	// x y r g b a
	point_buf := gfx_context.make_buffer(size: point_verts.len * 4, data: point_verts.data) or { panic(err.msg()) }
	point_pip := gfx_context.make_pipeline(
		shader:    shd
		layout:    [gfx.pos2(), gfx.col4()]
		primitive: .points
	) or { panic(err.msg()) }
	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.apply_pipeline(point_pip)
	gfx_context.apply_bindings(vertex_buffer: point_buf)
	gfx_context.draw(0, 2)
	gfx_context.end_pass()
	gfx_context.commit()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert px(buf, 1, 6, 2) == 255
	assert px(buf, 6, 1, 2) == 255
	lit := 0
	for y := 0; y < 8; y++ {
		for x := 0; x < 8; x++ {
			if px(buf, x, y, 0) + px(buf, x, y, 1) + px(buf, x, y, 2) > 0 {
				lit++
			}
		}
	}
	assert lit == 2

	gfx_context.destroy_buffer(line_buf)
	gfx_context.destroy_buffer(point_buf)
	gfx_context.destroy_pipeline(line_pip)
	gfx_context.destroy_pipeline(point_pip)
	gfx_context.destroy_shader(shd)
	gfx_context.destroy_image(img)
	buf.free()
	line_verts.free()
	point_verts.free()
	gfx_context.free()
}
