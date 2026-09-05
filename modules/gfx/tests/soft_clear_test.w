$import gfx

fn test_soft_clear() {
	gfx_context := gfx.new(label: 'clear-test') or { panic(err.msg()) }
	img := gfx_context.make_image(width: 8, height: 8) or { panic(err.msg()) }
	assert gfx_context.image_width(img) == 8
	assert gfx_context.image_height(img) == 8

	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(10, 20, 30)) or { panic(err.msg()) }
	gfx_context.end_pass()
	gfx_context.commit()

	buf := []u8{len: 8 * 8 * 4}
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert int(buf[0]) == 10
	assert int(buf[1]) == 20
	assert int(buf[2]) == 30
	assert int(buf[3]) == 255
	last :: ((7 * 8) + 7) * 4
	assert int(buf[last]) == 10
	assert int(buf[last + 3]) == 255

	gfx_context.begin_pass(target: img, clear_color: gfx.rgba(7, 7, 7, 7)) or { panic(err.msg()) }
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert int(buf[0]) == 7
	assert int(buf[3]) == 7

	gfx_context.destroy_image(img)
	gfx_context.read_pixels(img, buf) or {
		assert err.msg() == 'gfx: stale image handle'
		buf.free()
		gfx_context.free()
		return
	}
	panic('read_pixels on a destroyed image must fail')
}
