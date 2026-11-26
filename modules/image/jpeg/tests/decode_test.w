$import hash.crc
$import image
$import image.jpeg
$import image.png
$import os

c_testdata_dir :: '${@w.modules}/image/jpeg/tests/testdata'

c_images :: #{
	// file name to CRC-32 of the RGBA8 pixels decoded by libjpeg-turbo 3.2 (Pillow, `djpeg` for lossless files)
	'arithmetic.jpg': u32(0x35e234e5)
	'arithmetic_progressive.jpg': 0x35e234e5
	'arithmetic_restart.jpg': 0x8d25c538
	'baseline_411.jpg': 0xcf3844d6
	'baseline_420.jpg': 0x1842bbec
	'baseline_422.jpg': 0xb3dceab7
	'baseline_440.jpg': 0x23c86a4f
	'baseline_444.jpg': 0x4202890d
	'cmyk.jpg': 0x10f7d068
	'exif_3.jpg': 0xcb337c85
	'exif_6.jpg': 0x268539fd
	'exif_7.jpg': 0xcfdc4c73
	'fill_bytes.jpg': 0x1842bbec
	'gray.jpg': 0x893ea415
	'gray_progressive.jpg': 0x893ea415
	'lossless.jpg': 0x6d1a8ab7
	'lossless_12.jpg': 0x6d1a8ab7
	'lossless_16_gray.jpg': 0x249c0d61
	'lossless_restart.jpg': 0x6cc1598a
	'progressive_420.jpg': 0x35e234e5
	'progressive_444.jpg': 0x8d25c538
	'progressive_scans.jpg': 0x35e234e5
	'quant16.jpg': 0x972ac696
	'restart_progressive.jpg': 0x35e234e5
	'restart_rows.jpg': 0x35e234e5
	'rgb.jpg': 0x92940f30
	'rgb_411.jpg': 0x4402e32d
	'sampling_chroma_full.jpg': 0xb3db3560
	'sampling_mixed.jpg': 0x5936ab74
	'sequential_scans.jpg': 0x35e234e5
	'ycck.jpg': 0xa021372d
}

fn read_test_image(name string) !image.Image {
	return jpeg.read_file('${c_testdata_dir}/${name}'@temp)!
}

fn read_test_data(name string) ![]u8 {
	return os.read_bytes('${c_testdata_dir}/${name}'@temp)!
}

fn test_images_match_libjpeg() {
	for name, pixels_crc in c_images {
		im := read_test_image(name)!
		assert im.pixels.len == im.width * im.height * 4, name
		assert crc.crc32_bytes(im.pixels) == pixels_crc, name
		im.free()
	}
}

// max_difference returns the largest difference of the RGB samples of `a` and `b`.
fn max_difference(a &image.Image, b &image.Image) int {
	assert a.width == b.width
	assert a.height == b.height
	largest := 0
	for i in 0..a.pixels.len {
		if i % 4 == 3 {
			continue
		}
		difference := int(a.pixels[i]) - int(b.pixels[i])
		if difference > largest {
			largest = difference
		} else if -difference > largest {
			largest = -difference
		}
	}
	return largest
}

fn test_12bit_images_match_libjpeg() {
	for name in ['precision12', 'precision12_arithmetic'] {
		im := read_test_image('${name}.jpg'@temp)!
		reference := png.read_file('${c_testdata_dir}/${name}.png'@temp)!
		assert max_difference(&im, &reference) <= 3, name
		reference.free()
		im.free()
	}
}

fn test_orientation() {
	data := read_test_data('exif_6.jpg')!
	rotated := jpeg.decode(data)!
	assert rotated.width == 27
	assert rotated.height == 33
	stored := jpeg.decode_with(data, apply_orientation: false)!
	assert stored.width == 33
	assert stored.height == 27
	turned := stored.copy_rotated_90(1)
	assert turned.pixels == rotated.pixels
	turned.free()
	stored.free()
	rotated.free()
	data.free()
}

fn read_test_info(name string) !jpeg.Info {
	data := read_test_data(name)!
	defer {
		data.free()
	}
	return jpeg.decode_info(data)!
}

fn test_decode_info() {
	info := read_test_info('exif_6.jpg')!
	assert info.width == 33
	assert info.height == 27
	assert info.components == 3
	assert info.precision == 8
	assert info.process == .baseline
	assert !info.is_arithmetic
	assert info.orientation == 6
	progressive := read_test_info('arithmetic_progressive.jpg')!
	assert progressive.process == .progressive
	assert progressive.is_arithmetic
	assert progressive.orientation == 1
	lossless := read_test_info('lossless_12.jpg')!
	assert lossless.process == .lossless
	assert lossless.precision == 12
	extended := read_test_info('precision12.jpg')!
	assert extended.process == .extended
	assert read_test_info('gray.jpg')!.components == 1
	assert read_test_info('cmyk.jpg')!.components == 4
}

fn decode_error(data []u8) string {
	im := jpeg.decode(data) or { return err.msg() }
	im.free()
	return ''
}

// find_marker returns the index of the first `0xFF` `marker` bytes in `data`.
fn find_marker(data []u8, marker u8) int {
	for i in 0..data.len - 1 {
		if data[i] == 0xFF && data[i + 1] == marker {
			return i
		}
	}
	return -1
}

fn test_errors() {
	assert decode_error([]u8{len: 4}) == 'jpeg: missing SOI marker'
	assert decode_error([u8(0xFF), 0xD8, 0xFF, 0xD9]) == 'jpeg: no frame header'
	data := read_test_data('baseline_420.jpg')!
	defer {
		data.free()
	}
	sof := find_marker(data, 0xC0)
	sos := find_marker(data, 0xDA)
	truncated := []u8{len: data.len - 300}
	for i in 0..truncated.len {
		truncated[i] = data[i]
	}
	assert decode_error(truncated) == 'jpeg: entropy coded data is truncated'
	truncated.free()

	header_only := []u8{len: sos}
	for i in 0..sos {
		header_only[i] = data[i]
	}
	assert decode_error(header_only) == 'jpeg: file ends before the image data'
	header_only.free()

	patched := data.clone()
	patched[sof + 1] = 0xC5
	assert decode_error(patched) == 'jpeg: hierarchical JPEG (SOF5) is not supported'
	patched[sof + 1] = 0xCB
	assert decode_error(patched) == 'jpeg: lossless arithmetic coding (SOF11) is not supported'
	patched[sof + 1] = 0xC0
	patched[sof + 11] = 0x50
	assert decode_error(patched) == 'jpeg: invalid sampling factors 5x0'
	patched[sof + 11] = 0x22
	patched[sof + 12] = 3
	assert decode_error(patched) == 'jpeg: quantization table 3 is not defined'
	patched[sof + 12] = 0
	patched[sof + 9] = 2
	assert decode_error(patched) == 'jpeg: unsupported component count 2'
	patched[sof + 9] = 3
	patched[sof + 5] = 0
	patched[sof + 6] = 0
	assert decode_error(patched) == 'jpeg: frames with the height in a DNL marker are not supported'
	patched.free()
}

fn test_broken_files_do_not_crash() {
	for name in ['progressive_420.jpg', 'arithmetic_restart.jpg', 'lossless_restart.jpg'] {
		data := read_test_data(name)!
		for cut := 0; cut < data.len; cut += 181 {
			part := []u8{len: cut}
			for i in 0..cut {
				part[i] = data[i]
			}
			decode_error(part)
			part.free()
		}
		for at := 3; at < data.len; at += 163 {
			data[at] ^= u8(0x5A)
			decode_error(data)
			data[at] ^= u8(0x5A)
		}
		data.free()
	}
}

fn test_fractional_sampling() {
	data := read_test_data('rgb_411.jpg')!
	sof := find_marker(data, 0xC0)
	assert data[sof + 11] == 0x41
	assert data[sof + 14] == 0x11
	data[sof + 11] = 0x31
	data[sof + 14] = 0x21
	im := jpeg.decode(data)!
	assert im.width == 33
	assert im.height == 27
	im.free()
	data.free()
}
