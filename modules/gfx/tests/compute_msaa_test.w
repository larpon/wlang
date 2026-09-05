$import gfx

fn px(buf []u8, x int, y int, ch int) int {
	return int(buf[(((y * 4) + x) * 4) + ch])
}

fn test_compute_msaa() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	buf := []u8{len: 4 * 4 * 4}
	red := gfx_context.make_shader(source: 'compute { out_color = vec4(1.0, 0.0, 0.0, 1.0); }') or { panic(err.msg()) }

	img := gfx_context.make_image(width: 4, height: 4) or { panic(err.msg()) }
	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 255)) or { panic(err.msg()) }
	gfx_context.end_pass()
	gfx_context.dispatch(red, img) or { panic(err.msg()) }
	gfx_context.begin_pass(target: img, load: .load) or { panic(err.msg()) }
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert px(buf, 1, 2, 0) == 255
	assert px(buf, 1, 2, 2) == 0

	msaa_img := gfx_context.make_image(width: 4, height: 4, sample_count: 4) or { panic(err.msg()) }
	is_update_rejected := false
	gfx_context.update_image(msaa_img, buf) or {
		assert err.msg().contains('sample_count')
		is_update_rejected = true
	}
	assert is_update_rejected, 'update_image into a multisampled image must fail'
	gfx_context.dispatch(red, msaa_img) or {
		assert err.msg().contains('sample_count')
		buf.free()
		gfx_context.free()
		return
	}
	panic('dispatch into a multisampled image must fail')
}
