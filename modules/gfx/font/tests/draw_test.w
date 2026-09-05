$import gfx
$import gfx.font

fn tiny_ttf() []u8 {
	src :: [
		0, 1, 0, 0, 0, 7, 0, 64, 0, 2, 0, 48, 99, 109, 97, 112, 0, 0,
		0, 0, 0, 0, 0, 124, 0, 0, 0, 44, 103, 108, 121, 102, 0, 0, 0, 0,
		0, 0, 0, 168, 0, 0, 0, 34, 104, 101, 97, 100, 0, 0, 0, 0, 0, 0,
		0, 204, 0, 0, 0, 54, 104, 104, 101, 97, 0, 0, 0, 0, 0, 0, 1, 4,
		0, 0, 0, 36, 104, 109, 116, 120, 0, 0, 0, 0, 0, 0, 1, 40, 0, 0,
		0, 8, 108, 111, 99, 97, 0, 0, 0, 0, 0, 0, 1, 48, 0, 0, 0, 12,
		109, 97, 120, 112, 0, 0, 0, 0, 0, 0, 1, 60, 0, 0, 0, 6, 0, 0,
		0, 1, 0, 3, 0, 1, 0, 0, 0, 12, 0, 4, 0, 32, 0, 0, 0, 4,
		0, 4, 0, 1, 0, 0, 0, 65, 255, 255, 0, 0, 0, 65, 255, 255, 255, 192,
		0, 1, 0, 0, 0, 0, 0, 1, 0, 100, 0, 100, 2, 188, 2, 188, 0, 3,
		0, 0, 1, 1, 1, 1, 0, 100, 2, 88, 0, 0, 253, 168, 0, 100, 0, 0,
		2, 88, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
		95, 15, 60, 245, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
		0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 32, 3, 32, 0, 0, 0, 8,
		0, 2, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 3, 32, 255, 56, 0, 0,
		3, 32, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0,
		0, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 3, 32, 0, 100, 0, 0,
		0, 0, 0, 0, 0, 0, 0, 0, 0, 34, 0, 0, 80, 0, 0, 2, 0, 0,
	]
	out := []u8{len: src.len}
	for i := 0; i < src.len; i++ {
		out[i] = u8(src[i])
	}
	return out
}

fn test_font_draw() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	data := tiny_ttf()
	loaded_font := font.load_from_bytes(data, context.@allocator) or { panic(err.msg()) }

	img := gfx_context.make_image(width: 32, height: 24) or { panic(err.msg()) }
	buf := []u8{len: 32 * 24 * 4}

	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	pen :: loaded_font.draw_text(gfx_context, 'A', 4, 20, size: 16.0, color: gfx.rgb(255, 255, 255))
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }

	assert pen > 14 && pen < 18

	lit := 0
	for i := 0; i < buf.len; i += 4 {
		if int(buf[i]) > 200 {
			lit++
		}
	}
	assert lit > 60

	w :: loaded_font.text_width('AAA', 16.0)
	assert w > 35.0 && w < 40.0

	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	loaded_font.draw_text(gfx_context, 'A', 0, 22, size: 64.0, color: gfx.rgb(255, 0, 0))
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	red := 0
	for i := 0; i < buf.len; i += 4 {
		if int(buf[i]) > 200 && int(buf[i + 1]) < 60 {
			red++
		}
	}
	assert red > 0

	buf.free()
	data.free()
	loaded_font.free()
	gfx_context.free()
}

fn test_font_draw_utf8() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	data := tiny_ttf()
	// end code, start code and id delta of cmap segment 0 map `€` (U+20AC, 3 UTF-8 bytes) to glyph 1 instead of `A`
	data[150] = 0x20
	data[151] = 0xac
	data[156] = 0x20
	data[157] = 0xac
	data[160] = 0xdf
	data[161] = 0x55
	loaded_font := font.load_from_bytes(data, context.@allocator) or { panic(err.msg()) }

	euro_width :: loaded_font.text_width('€', 16.0)
	assert euro_width > 12.0 && euro_width < 13.0
	assert loaded_font.text_width('€€€', 16.0) == 3 * euro_width
	assert loaded_font.text_width('€', 16.0, encoding: .latin1) == 0.0
	assert loaded_font.text_width('\xe2\x82', 16.0) == 0.0

	img := gfx_context.make_image(width: 32, height: 24) or { panic(err.msg()) }
	buf := []u8{len: 32 * 24 * 4}
	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	pen :: loaded_font.draw_text(gfx_context, '€', 4, 20, size: 16.0, color: gfx.rgb(255, 255, 255))
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }

	assert pen > 14 && pen < 18
	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	latin1_pen :: loaded_font.draw_text(gfx_context, '€', 4, 20, encoding: .latin1)
	gfx_context.end_pass()
	assert latin1_pen == 4
	lit := 0
	for i := 0; i < buf.len; i += 4 {
		if int(buf[i]) > 200 {
			lit++
		}
	}
	assert lit > 60

	buf.free()
	data.free()
	loaded_font.free()
	gfx_context.free()
}
