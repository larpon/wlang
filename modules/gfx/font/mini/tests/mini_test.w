$import gfx
$import gfx.font.mini

fn test_glyph_index() {
	assert mini.glyph_index(` `) == -1
	assert mini.glyph_index(0x7f) == -1
	assert mini.glyph_index(0xa0) == -1
	assert mini.glyph_index(`!`) == 0
	assert mini.glyph_index(`~`) == 93
	assert mini.glyph_index(0xa1) == 94
	assert mini.glyph_index(0xff) == 188
	assert mini.glyph_index(0x20ac) == 189
}

fn test_glyph_row() {
	excl :: mini.glyph_index(`!`)
	assert mini.glyph_row(excl, 0) == 0x18
	assert mini.glyph_row(excl, 7) == 0x00
	missing :: mini.glyph_index(0x20ac)
	assert mini.glyph_row(missing, 0) == 0x55
	assert mini.glyph_row(missing, 1) == 0xaa
}

fn test_text_width() {
	assert mini.text_width('', 1) == 0
	assert mini.text_width('abc', 1) == 24
	assert mini.text_width('a€ ', 2) == 48
}

fn test_draw_text() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	img := gfx_context.make_image(width: 40, height: 20) or { panic(err.msg()) }
	buf := []u8{len: 40 * 20 * 4}

	gfx_context.set_color(gfx.rgb(0, 0, 255))
	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	pen :: mini.draw_text(gfx_context, ' !', 4, 2, color: gfx.rgb(255, 0, 0), scale: 2)
	gfx_context.end_pass()
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }

	assert pen == 4 + 2 * 16
	assert gfx_context.color() == gfx.rgb(0, 0, 255)
	// ` ` draws nothing, `!` starts at x 4 + 16 with 2x2 pixels
	for y := 0; y < 20; y++ {
		for x := 0; x < 40; x++ {
			is_lit :: buf[(y * 40 + x) * 4] > 200
			column :: (x - 20) / 2
			row :: (y - 2) / 2
			expected :: x >= 20 && x < 36 && y >= 2 && y < 18 && mini.glyph_row(0, row) & (u8(1) << column) != 0
			assert is_lit == expected, 'pixel ${x},${y}'
		}
	}

	buf.free()
	gfx_context.free()
}
