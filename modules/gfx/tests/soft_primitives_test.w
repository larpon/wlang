$import gfx

fn px(buf []u8, x int, y int, ch int) int {
	return int(buf[(((y * 8) + x) * 4) + ch])
}

fn test_soft_primitives() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	img := gfx_context.make_image(width: 8, height: 8) or { panic(err.msg()) }
	buf := []u8{len: 8 * 8 * 4}

	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }

	gfx_context.set_color(gfx.rgb(200, 0, 0))
	gfx_context.fill_rect(2, 2, 4, 4)

	gfx_context.push_state() or { panic(err.msg()) }
	gfx_context.set_color(gfx.rgb(0, 250, 0))
	assert int(gfx_context.color().g) == 250
	gfx_context.draw_line(0, 7, 7, 0)
	gfx_context.pop_state() or { panic(err.msg()) }
	assert int(gfx_context.color().r) == 200

	gfx_context.draw_point(7, 7)
	gfx_context.set_color(gfx.rgba(255, 255, 255, 128))
	gfx_context.draw_point(0, 0)

	gfx_context.end_pass()
	gfx_context.commit()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }

	assert px(buf, 2, 2, 0) == 200
	assert px(buf, 5, 5, 0) == 200
	assert px(buf, 1, 2, 0) == 0
	assert px(buf, 6, 6, 0) == 0
	assert px(buf, 0, 7, 1) == 250
	assert px(buf, 7, 0, 1) == 250
	assert px(buf, 4, 3, 1) == 250
	assert px(buf, 7, 7, 0) == 200
	assert px(buf, 0, 0, 0) == 128
	assert px(buf, 0, 0, 3) == 255

	tri := gfx_context.make_image(width: 8, height: 8) or { panic(err.msg()) }
	gfx_context.begin_pass(target: tri, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.set_color(gfx.rgb(0, 0, 210))
	gfx_context.fill_triangle(0, 0, 7, 0, 0, 7)
	gfx_context.end_pass()
	gfx_context.read_pixels(tri, buf) or { panic(err.msg()) }
	assert px(buf, 0, 0, 2) == 210
	assert px(buf, 1, 1, 2) == 210
	assert px(buf, 3, 3, 2) == 210
	assert px(buf, 7, 7, 2) == 0
	assert px(buf, 5, 4, 2) == 0

	region := []u8{len: 2 * 2 * 4}
	gfx_context.read_region(tri, 4, 2, 2, 2, region) or { panic(err.msg()) }
	assert int(region[2]) == 210
	assert int(region[(1 * 4) + 2]) == 210
	assert int(region[(2 * 4) + 2]) == 210
	assert int(region[(3 * 4) + 2]) == 0
	gfx_context.read_region(tri, 7, 7, 2, 2, region) or {
		region.free()
		buf.free()
		gfx_context.free()
		return
	}
	panic('read_region outside the image must fail')
}
