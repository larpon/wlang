$import archive.zip
$import encoding.binary
$import hash.adler32
$import hash.crc
$import image
$import image.png
$import os

c_testdata_dir :: '${@w.modules}/image/png/tests/testdata'

c_images :: #{
	// file name to CRC-32 of RGBA8 pixels
	'gray1.png': u32(0xf2c6c8e2)
	'gray16.png': 0x239afd4b
	'gray4_interlaced.png': 0xfca0aacf
	'gray8_key.png': 0xcc797b48
	'gray_alpha8.png': 0x6b72dd69
	'palette2.png': 0x3eb68930
	'palette4_alpha.png': 0xbaedf0df
	'palette8_alpha.png': 0xfc02b249
	'rgb8.png': 0xa6aa63a0
	'rgb8_key.png': 0xe68b55d3
	'rgba16_interlaced.png': 0xee424382
	'rgba8_filters.png': 0xee424382
	'rgba8_interlaced.png': 0xee424382
}

c_small_interlaced :: #{
	// file name to CRC-32 of RGBA8 pixels
	'rgba8_interlaced_1x1.png': u32(0x01ca8f2a)
	'rgba8_interlaced_2x7.png': 0x26a8a36e
	'rgba8_interlaced_3x2.png': 0xe1398bad
	'rgba8_interlaced_6x5.png': 0x84898475
}

fn read_test_image(name string) !image.Image {
	return png.read_file('${c_testdata_dir}/${name}'@temp)!
}

fn test_images_match_pillow() ! {
	for name, pixels_crc in c_images {
		im := read_test_image(name)!
		assert im.width == 13, name
		assert im.height == 11, name
		assert crc.crc32_bytes(im.pixels) == pixels_crc, name
		im.free()
	}
}

fn test_small_interlaced_images() ! {
	for name, pixels_crc in c_small_interlaced {
		im := read_test_image(name)!
		assert im.width * im.height * 4 == im.pixels.len, name
		assert crc.crc32_bytes(im.pixels) == pixels_crc, name
		im.free()
	}
}

fn test_pixel_values() ! {
	im := read_test_image('rgba8_filters.png')!
	assert im.color_at(0, 0)!.rgba() == u32(0x00356a9f)
	assert im.color_at(12, 10)!.rgba() == u32(0x92c7fc31)
	im.free()
	keyed := read_test_image('rgb8_key.png')!
	assert keyed.color_at(3, 2)!.rgba() & u32(0xFF) == u32(0)
	assert keyed.color_at(0, 0)!.rgba() == u32(0x00356aff)
	keyed.free()
}

fn decode_error(data []u8) string {
	im := png.decode(data) or { return err.msg() }
	im.free()
	return ''
}

fn test_errors() ! {
	data := os.read_bytes('${c_testdata_dir}/rgb8.png'@temp)!
	assert decode_error([]u8{len: 4}).contains('signature')
	truncated := []u8{len: data.len - 20}
	for i in 0..truncated.len {
		truncated[i] = data[i]
	}
	assert decode_error(truncated).contains('truncated')
	data[40] = data[40] ^ u8(1)
	assert decode_error(data).contains('CRC mismatch')
	truncated.free()
	data.free()
}

struct Builder {
	data []u8
}

fn make_builder(width int, height int, bit_depth int, color_type int) Builder {
	b := Builder{
		data: []u8{}
	}
	for v in png.c_signature {
		b.data << v
	}
	header := []u8{len: 13}
	binary.write_be_u32(header, 0, u32(width))
	binary.write_be_u32(header, 4, u32(height))
	header[8] = u8(bit_depth)
	header[9] = u8(color_type)
	b.chunk('IHDR', header)
	header.free()
	return b
}

fn (b &Builder) add(bytes []u8) {
	for v in bytes {
		b.data << v
	}
}

fn (b &Builder) chunk(kind string, body []u8) {
	length := []u8{len: 4}
	binary.write_be_u32(length, 0, u32(body.len))
	b.add(length)
	start :: b.data.len
	for i in 0..4 {
		b.data << kind[i]
	}
	b.add(body)
	binary.write_be_u32(length, 0, crc.crc32(&u8(b.data.data) + start, body.len + 4))
	b.add(length)
	length.free()
}

fn (b &Builder) image_data(raw []u8) ! {
	compressed := zip.deflate_bytes(raw, level: 1)!
	stream := []u8{len: 2 + compressed.len + 4}
	stream[0] = u8(0x78)
	stream[1] = u8(0x01)
	for i in 0..compressed.len {
		stream[2 + i] = compressed[i]
	}
	binary.write_be_u32(stream, stream.len - 4, adler32.sum_bytes(raw))
	b.chunk('IDAT', stream)
	stream.free()
	compressed.free()
}

fn (b &Builder) finish() []u8 {
	b.chunk('IEND', []u8{})
	return b.data
}

fn test_broken_files() ! {
	// 1x1 RGBA pixel, 5 bytes of raw data, inflating to 64 KiB
	bomb := make_builder(1, 1, 8, 6)
	bomb.image_data([]u8{len: 1 << 16})!
	assert decode_error(bomb.finish()) == 'png: image data has more than 5 bytes of image size'

	short := make_builder(2, 1, 8, 6)
	short.image_data([]u8{len: 5})!
	assert decode_error(short.finish()) == 'png: image data has 5 bytes, expected 9'

	bad_filter := make_builder(1, 1, 8, 6)
	bad_filter.image_data([]u8{len: 5, init: 5})!
	assert decode_error(bad_filter.finish()) == 'png: invalid filter type 5'

	bad_index := make_builder(2, 1, 8, 3)
	bad_index.chunk('PLTE', [u8(255), 0, 0])
	bad_index.image_data([u8(0), 0, 1])!
	assert decode_error(bad_index.finish()) == 'png: palette index 1 out of range'

	gray_palette := make_builder(1, 1, 8, 0)
	gray_palette.chunk('PLTE', [u8(255), 0, 0])
	gray_palette.image_data([u8(0), 0])!
	assert decode_error(gray_palette.finish()) == 'png: PLTE chunk in a gray image'

	split := make_builder(1, 1, 8, 0)
	split.image_data([u8(0), 0])!
	split.chunk('tEXt', 'a\0b'.bytes())
	split.image_data([u8(0), 0])!
	assert decode_error(split.finish()) == 'png: IDAT chunks are not consecutive'

	late_palette := make_builder(1, 1, 8, 3)
	late_palette.image_data([u8(0), 0])!
	late_palette.chunk('PLTE', [u8(255), 0, 0])
	assert decode_error(late_palette.finish()) == 'png: PLTE chunk after IDAT chunk'
}

fn test_skips_broken_ancillary_chunks() ! {
	b := make_builder(2, 1, 8, 3)
	b.chunk('tRNS', [u8(0)]) // before PLTE
	b.chunk('PLTE', [u8(255), 0, 0, 0, 255, 0])
	b.chunk('tRNS', [u8(1), 2, 3]) // more entries than in palette
	b.chunk('tEXt', 'a\0b'.bytes())
	b.data[b.data.len - 1] ^= u8(1) // CRC mismatch
	b.image_data([u8(0), 0, 1])!
	im := png.decode(b.finish())!
	assert im.pixels == [u8(255), 0, 0, 255, 0, 255, 0, 255]
	im.free()

	key := make_builder(1, 1, 8, 6)
	key.chunk('tRNS', [u8(0), 0]) // color key in RGBA image
	key.image_data([u8(0), 1, 2, 3, 4])!
	keyed := png.decode(key.finish())!
	assert keyed.pixels == [u8(1), 2, 3, 4]
	keyed.free()
}
