$import image

fn rgba_at(im &image.Image, x int, y int) u32 {
	return im.color_at(x, y) or { panic(err.msg()) }.rgba()
}

fn make_numbered(width int, height int) !image.Image {
	im := image.make(width, height)!
	for y in 0..height {
		for x in 0..width {
			im.set_color(x, y, image.color((u32(x) << 24) | (u32(y) << 16) | 0xff))!
		}
	}
	return im
}

fn test_make_color_and_free() {
	im := image.make(3, 2)!
	assert im.width == 3
	assert im.height == 2
	assert im.pixels.len == 24
	assert rgba_at(&im, 2, 1) == u32(0)
	im.set_color(2, 1, image.Color{
		r: 1
		g: 2
		b: 3
		a: 4
	})!
	assert rgba_at(&im, 2, 1) == u32(0x01020304)
	assert image.color(0x01020304).g == 2
	assert im.is_inside(2, 1)
	assert !im.is_inside(3, 0)
	im.color_at(3, 0) or {
		assert err.msg() == 'image: pixel 3, 0 is outside image region 0, 0, 3, 2'
	}
	im.set_color(-1, 0, image.color(0)) or {
		assert err.msg() == 'image: pixel -1, 0 is outside image region 0, 0, 3, 2'
	}
	im.free()
	image.make(0, 4) or {
		assert err.msg() == 'image: invalid size 0x4'
		return
	}
	assert false
}

fn test_from_pixels_clone_fill() {
	im := image.from_pixels(1, 2, [u8(1), 2, 3, 4, 5, 6, 7, 8], context.@allocator)!
	assert rgba_at(&im, 0, 1) == u32(0x05060708)
	copy := im.clone(context.@allocator)
	im.fill(image.color(0xaabbccdd))
	assert rgba_at(&im, 0, 1) == u32(0xaabbccdd)
	assert rgba_at(&copy, 0, 1) == u32(0x05060708)
	copy.free()
	im.free()
	image.from_pixels(2, 2, [u8(1), 2, 3, 4], context.@allocator) or {
		assert err.msg() == 'image: 4 bytes are not 2x2 pixels'
		return
	}
	assert false
}

fn test_crop_and_paste() {
	src := make_numbered(4, 3)!
	defer {
		src.free()
	}
	part := src.crop(1, 1, 2, 2, context.@allocator)!
	assert rgba_at(&part, 0, 0) == u32(0x010100ff)
	assert rgba_at(&part, 1, 1) == u32(0x020200ff)
	src.crop(3, 0, 2, 1, context.@allocator) or {
		assert err.msg() == 'image: region 3, 0, 2, 1 is not a region of image 0, 0, 4, 3'
	}
	dst := image.make(3, 3)!
	// top left pixel of `part` is dropped
	dst.paste(&part, -1, 2)
	assert rgba_at(&dst, 0, 2) == u32(0x020100ff)
	assert rgba_at(&dst, 1, 2) == u32(0)
	dst.paste(&part, 5, 5)
	dst.free()
	part.free()
}

fn test_draw_blends() {
	dst := image.make(2, 1)!
	dst.set_color(0, 0, image.color(0xffffffff))!
	src := image.make(2, 1)!
	src.fill(image.color(0xff000080))
	dst.draw(&src, 0, 0)
	assert rgba_at(&dst, 0, 0) == u32(0xff7f7fff)

	assert rgba_at(&dst, 1, 0) == u32(0xff000080)
	dst.free()
	src.free()
}

fn test_flip_and_rotate() {
	src := make_numbered(3, 2)!
	defer {
		src.free()
	}
	flipped := src.clone(context.@allocator)
	flipped.flip_horizontal()
	assert rgba_at(&flipped, 0, 1) == u32(0x020100ff)
	flipped.flip_vertical()
	assert rgba_at(&flipped, 0, 0) == u32(0x020100ff)
	flipped.free()
	for turns in 1..4 {
		out := src.copy_rotated_90(turns, context.@allocator)
		assert out.width == if turns == 2 { 3 } else { 2 }
		for y in 0..src.height {
			for x in 0..src.width {
				to_x := if turns == 1 { src.height - 1 - y } else if turns == 2 { src.width - 1 - x } else { y }
				to_y := if turns == 1 { x } else if turns == 2 { src.height - 1 - y } else { src.width - 1 - x }
				assert rgba_at(&out, to_x, to_y) == rgba_at(&src, x, y)
			}
		}
		out.free()
	}
	back := src.copy_rotated_90(-4, context.@allocator)
	assert back.pixels == src.pixels
	back.free()
}
