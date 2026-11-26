$import image
$import image.jpeg
$import image.png
$import os

c_testdata_dir :: '${@w.modules}/image/jpeg/tests/testdata'

fn read_source() !image.Image {
	return png.read_file('${c_testdata_dir}/source.png'@temp)!
}

// check_same_as_libjpeg checks that `config` encodes `src` to the bytes of `cjpeg` output file `name`.
fn check_same_as_libjpeg(src &image.Image, name string, config jpeg.EncodeConfig) ! {
	data := jpeg.encode(src, config)!
	expected := os.read_bytes('${c_testdata_dir}/${name}'@temp)!
	assert data == expected, name
	expected.free()
	data.free()
}

fn test_encode_matches_libjpeg() {
	src := read_source()!
	check_same_as_libjpeg(&src, 'cjpeg_q90.jpg', jpeg.EncodeConfig{})!
	check_same_as_libjpeg(&src, 'cjpeg_q75_progressive.jpg', quality: 75, progressive: true)!
	check_same_as_libjpeg(&src, 'cjpeg_q60_444_restart.jpg', quality: 60, subsampling: .yuv444, restart_interval: 2)!
	check_same_as_libjpeg(&src, 'cjpeg_q80_422_optimize.jpg', quality: 80, subsampling: .yuv422, optimize_huffman: true)!
	check_same_as_libjpeg(&src, 'cjpeg_q70_gray_progressive.jpg',
		quality:          70
		grayscale:        true
		progressive:      true
		restart_interval: 3
	)!
	src.free()
}

fn make_pattern(width int, height int) !image.Image {
	im := image.make(width, height)!
	for y in 0..height {
		for x in 0..width {
			im.set_color(x, y, image.Color{
				r: u8(x * 6 + 20)
				g: u8(y * 5 + 40)
				b: u8((x + y) * 4)
				a: 255
			})!
		}
	}
	return im
}

// mean_squared_error returns the mean squared difference of the RGB samples of `a` and `b`.
fn mean_squared_error(a &image.Image, b &image.Image) f64 {
	assert a.width == b.width
	assert a.height == b.height
	sum := 0.0
	for i in 0..a.pixels.len {
		if i % 4 != 3 {
			difference := f64(int(a.pixels[i]) - int(b.pixels[i]))
			sum += difference * difference
		}
	}
	return sum / f64(a.width * a.height * 3)
}

fn test_encode_then_decode() {
	widths := [4]int{1, 2, 9, 33}
	heights := [4]int{1, 3, 17, 20}
	for i in 0..4 {
		src := make_pattern(widths[i], heights[i])!
		for subsampling in [jpeg.Subsampling.yuv444, .yuv422, .yuv420] {
			for is_progressive in [false, true] {
				data := jpeg.encode(&src, subsampling: subsampling, progressive: is_progressive)!
				back := jpeg.decode(data)!
				assert mean_squared_error(&src, &back) < 65.0, '${src.width}x${src.height} ${subsampling}'
				back.free()
				data.free()
			}
		}
		src.free()
	}
}

fn test_encode_grayscale() {
	src := make_pattern(17, 9)!
	data := jpeg.encode(&src, grayscale: true, quality: 100, optimize_huffman: true)!
	info := jpeg.decode_info(data)!
	assert info.components == 1
	back := jpeg.decode(data)!
	for i := 0; i < back.pixels.len; i += 4 {
		assert back.pixels[i] == back.pixels[i + 1]
		assert back.pixels[i] == back.pixels[i + 2]
		luma := (19595 * int(src.pixels[i]) + 38470 * int(src.pixels[i + 1]) + 7471 * int(src.pixels[i + 2]) + 32768) >> 16
		difference := int(back.pixels[i]) - luma
		assert difference >= -3 && difference <= 3
	}
	back.free()
	data.free()
	src.free()
}

fn test_quality_changes_size() {
	src := read_source()!
	small := jpeg.encode(&src, quality: 10)!
	large := jpeg.encode(&src, quality: 100)!
	assert small.len * 2 < large.len
	large.free()
	small.free()
	src.free()
}

fn test_write_file_then_read_file() {
	path := '${os.temp_dir()}/w_image_jpeg_encode_test_${os.getpid()}.jpg'
	src := make_pattern(20, 9)!
	jpeg.write_file(path, &src, quality: 95, subsampling: .yuv444)!
	back := jpeg.read_file(path)!
	assert mean_squared_error(&src, &back) < 10.0
	os.rm(path)!
	back.free()
	src.free()
}

fn encode_error(im &image.Image, config jpeg.EncodeConfig) string {
	data := jpeg.encode(im, config) or { return err.msg() }
	data.free()
	return ''
}

fn test_encode_errors() {
	empty := image.Image{}
	assert encode_error(&empty, jpeg.EncodeConfig{}).contains('cannot encode')
	src := make_pattern(4, 4)!
	assert encode_error(&src, quality: 0) == 'jpeg: invalid quality 0, expected 1 to 100'
	assert encode_error(&src, quality: 101) == 'jpeg: invalid quality 101, expected 1 to 100'
	assert encode_error(&src, restart_interval: -1) == 'jpeg: invalid restart interval -1, expected 0 to 65535'
	src.free()
}
