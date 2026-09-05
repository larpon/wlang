$import gfx

fn px(buf []u8, x int, y int, ch int) int {
	return int(buf[(((y * 8) + x) * 4) + ch])
}

fn test_aa_primitives() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	img := gfx_context.make_image(width: 8, height: 8) or { panic(err.msg()) }
	buf := []u8{len: 8 * 8 * 4}

	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.set_aa(true)
	gfx_context.set_color(gfx.rgb(255, 255, 255))
	gfx_context.fill_triangle(0, 0, 8, 0, 0, 8)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert px(buf, 1, 1, 0) == 255
	assert px(buf, 7, 7, 0) == 0
	edge :: px(buf, 3, 4, 0)
	assert edge > 60 && edge < 200
	edge2 :: px(buf, 4, 3, 0)
	assert edge2 > 60 && edge2 < 200

	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.set_aa(true)
	gfx_context.set_color(gfx.rgb(255, 255, 255))
	gfx_context.draw_line(0, 0, 7, 3)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	partial := 0
	full := 0
	for y := 0; y < 8; y++ {
		for x := 0; x < 8; x++ {
			v :: px(buf, x, y, 0)
			if v > 0 && v < 255 {
				partial++
			}
			if v == 255 {
				full++
			}
		}
	}
	assert partial > 3
	assert full <= 2

	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.set_aa(false)
	gfx_context.push_state() or { panic(err.msg()) }
	gfx_context.set_aa(true)
	gfx_context.pop_state() or { panic(err.msg()) }
	gfx_context.set_color(gfx.rgb(255, 255, 255))
	gfx_context.fill_triangle(0, 0, 8, 0, 0, 8)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert px(buf, 3, 4, 0) == 255

	buf.free()
	gfx_context.free()
}
