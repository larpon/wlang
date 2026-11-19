$import image
$import image.png
$import os

fn make_pattern(width int, height int) !image.Image {
	im := image.make(width, height)!
	for y in 0..height {
		for x in 0..width {
			im.set_color(x, y, image.Color{
				r: u8((x * 37 + y * 11) & 0xFF)
				g: u8((x * y) & 0xFF)
				b: u8((y * 53) & 0xFF)
				a: u8((x * 29 + y * 3) & 0xFF)
			})!
		}
	}
	return im
}

fn assert_same_pixels(a &image.Image, b &image.Image) {
	assert a.width == b.width
	assert a.height == b.height
	for i in 0..a.pixels.len {
		assert a.pixels[i] == b.pixels[i]
	}
}

fn test_encode_then_decode() ! {
	for side in [1, 2, 7, 19] {
		src := make_pattern(side, side + 3)!
		data := png.encode(&src)!
		for i in 0..8 {
			assert data[i] == png.c_signature[i]
		}
		back := png.decode(data)!
		assert_same_pixels(&src, &back)
		back.free()
		data.free()
		src.free()
	}
}

fn test_solid_image_compresses() ! {
	src := image.make(32, 32)!
	src.fill(image.color(0xc86432ff))
	data := png.encode(&src)!
	assert data.len < 120
	back := png.decode(data)!
	assert_same_pixels(&src, &back)
	back.free()
	data.free()
	src.free()
}

fn test_write_file_then_read_file() ! {
	path := '${os.temp_dir()}/w_image_png_encode_test_${os.getpid()}.png'
	src := make_pattern(20, 9)!
	png.write_file(path, &src)!
	back := png.read_file(path)!
	assert_same_pixels(&src, &back)
	os.rm(path)!
	back.free()
	src.free()
}

fn test_encode_rejects_empty_image() {
	empty := image.Image{}
	png.encode(&empty) or {
		assert err.msg().contains('cannot encode')
		return
	}
	assert false
}
