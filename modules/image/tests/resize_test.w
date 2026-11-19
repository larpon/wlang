$import image

fn rgba_at(im &image.Image, x int, y int) u32 {
	return im.color_at(x, y) or { panic(err.msg()) }.rgba()
}

fn make_2x2(top_left u32, top_right u32, bottom_left u32, bottom_right u32) !image.Image {
	im := image.make(2, 2)!
	im.set_color(0, 0, image.color(top_left))!
	im.set_color(1, 0, image.color(top_right))!
	im.set_color(0, 1, image.color(bottom_left))!
	im.set_color(1, 1, image.color(bottom_right))!
	return im
}

fn test_checkerboard_is_averaged_in_linear_light() {
	src := make_2x2(0xffffffff, 0x000000ff, 0x000000ff, 0xffffffff)!
	defer {
		src.free()
	}

	// 50 % light is 188 in sRGB
	linear := image.copy_resized(&src, 1, 1)!
	assert rgba_at(&linear, 0, 0) == u32(0xbcbcbcff)
	linear.free()
	srgb := image.copy_resized(&src, 1, 1, linear_light: false)!
	assert rgba_at(&srgb, 0, 0) == u32(0x808080ff)
	srgb.free()
}

fn test_2x2_average() {
	src := make_2x2(0x000000ff, 0x640000ff, 0x00c800ff, 0x000028ff)!
	dst := image.copy_resized(&src, 1, 1, linear_light: false)!
	assert rgba_at(&dst, 0, 0) == u32(0x19320aff)
	dst.free()
	src.free()
}

fn test_fractional_coverage() {
	src := image.make(3, 1)!
	src.set_color(0, 0, image.color(0x000000ff))!
	src.set_color(1, 0, image.color(0x5a5a5aff))!
	src.set_color(2, 0, image.color(0xb4b4b4ff))!
	dst := image.copy_resized(&src, 2, 1, linear_light: false)!
	assert rgba_at(&dst, 0, 0) == u32(0x1e1e1eff)
	assert rgba_at(&dst, 1, 0) == u32(0x969696ff)
	dst.free()
	src.free()
}

fn test_transparent_pixels_do_not_darken() {
	src := make_2x2(0xff0000ff, 0, 0, 0xff0000ff)!
	dst := image.copy_resized(&src, 1, 1)!
	assert rgba_at(&dst, 0, 0) == u32(0xff000080)
	dst.free()
	src.free()
	clear := image.make(4, 4)!
	for filter in [image.Filter.area, .bilinear, .mitchell, .lanczos3] {
		small := image.copy_resized(&clear, 2, 3, filter: filter)!
		assert rgba_at(&small, 1, 1) == u32(0)
		small.free()
	}
	clear.free()
}

fn test_upscale_bilinear() {
	src := image.make(2, 1)!
	src.set_color(0, 0, image.color(0x000000ff))!
	src.set_color(1, 0, image.color(0xffffffff))!
	dst := image.copy_resized(&src, 4, 3, filter: .bilinear, linear_light: false)!
	for y in 0..3 {
		assert rgba_at(&dst, 0, y) == u32(0x000000ff)
		assert rgba_at(&dst, 1, y) == u32(0x404040ff)
		assert rgba_at(&dst, 2, y) == u32(0xbfbfbfff)
		assert rgba_at(&dst, 3, y) == u32(0xffffffff)
	}
	dst.free()
	src.free()
}

fn test_upscale_step_keeps_flat_areas() {
	src := image.make(8, 1)!
	src.fill(image.color(0x000000ff))
	for x in 4..8 {
		src.set_color(x, 0, image.color(0xffffffff))!
	}
	for filter in [image.Filter.auto, .area, .bilinear, .mitchell, .lanczos3] {
		dst := image.copy_resized(&src, 32, 1, filter: filter)!
		assert rgba_at(&dst, 0, 0) == u32(0x000000ff)
		assert rgba_at(&dst, 31, 0) == u32(0xffffffff)
		if filter != .lanczos3 {
			// lanczos rings
			for x in 1..32 {
				assert dst.color_at(x, 0)!.r >= dst.color_at(x - 1, 0)!.r
			}
		}
		dst.free()
	}
	src.free()
}

fn test_same_size_is_a_copy() {
	src := make_2x2(0x01020304, 0x05060708, 0x090a0b0c, 0x0d0e0f10)!
	dst := image.copy_resized(&src, 2, 2, filter: .lanczos3)!
	assert dst.pixels == src.pixels
	dst.free()
	src.free()
}

fn test_errors() {
	src := image.make(2, 2)!
	defer {
		src.free()
	}
	image.copy_resized(&src, 0, 2) or {
		assert err.msg() == 'image: invalid size 0x2'
		return
	}
	assert false
}
