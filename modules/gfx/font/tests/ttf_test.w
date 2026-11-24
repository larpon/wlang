$import encoding.binary
$import gfx.font
$import mem.leak

// tiny_ttf returns a minimal 324 byte TrueType font with one square glyph
// (x/y 100..700 in a 1024 unit em) mapped to 'A' to avoid external font dependencies for now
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

fn test_font_ttf() {
	data := tiny_ttf()
	loaded_font := font.load_from_bytes(data, context.@allocator) or { panic(err.msg()) }

	assert loaded_font.units_per_em == 1024
	assert loaded_font.num_glyphs == 2
	assert loaded_font.glyph_index(65) == 1
	assert loaded_font.glyph_index(66) == 0

	adv :: loaded_font.advance_pixels(65, 16.0)
	assert adv > 12.0 && adv < 13.0

	g := loaded_font.rasterize(65, 16.0, context.@allocator) or { panic(err.msg()) }
	assert g.w >= 11 && g.w <= 14
	assert g.h >= 11 && g.h <= 14

	center :: int(g.alpha_at(g.w / 2, g.h / 2))
	assert center == 255
	corner :: int(g.alpha_at(0, 0))
	assert corner < 128

	solid := 0
	for y := 0; y < g.h; y++ {
		for x := 0; x < g.w; x++ {
			if int(g.alpha_at(x, y)) > 200 {
				solid++
			}
		}
	}
	assert solid > (g.w * g.h) / 2

	g2 := loaded_font.rasterize(65, 32.0, context.@allocator) or { panic(err.msg()) }
	assert g2.w > g.w && g2.h > g.h

	assert loaded_font.line_height(16.0) > 0.0
	assert loaded_font.line_height(32.0) > loaded_font.line_height(16.0)

	notdef := loaded_font.rasterize(66, 16.0, context.@allocator) or { panic(err.msg()) }

	notdef.free()
	g2.free()
	g.free()
	loaded_font.free()
	data.free()
}

fn test_font_ttf_unknown_cmap_platform() {
	data := tiny_ttf()
	cmap_platform_id_offset :: 128
	assert binary.read_be_u16(data, cmap_platform_id_offset) == u16(3)
	binary.write_be_u16(&data, cmap_platform_id_offset, 7)
	assert load_error_without_leak(data).contains('no usable unicode cmap subtable')
	data.free()
}

// composite_ttf returns `tiny_ttf` plus glyph 2 ('B'), composite glyph of two moved squares
fn composite_ttf() []u8 {
	src :: [
		0, 1, 0, 0, 0, 7,
		0, 64, 0, 2, 0, 48,
		99, 109, 97, 112, 0, 0,
		0, 0, 0, 0, 0, 124,
		0, 0, 0, 44, 103, 108,
		121, 102, 0, 0, 0, 0,
		0, 0, 0, 168, 0, 0,
		0, 60, 104, 101, 97, 100,
		0, 0, 0, 0, 0, 0,
		0, 228, 0, 0, 0, 56,
		104, 104, 101, 97, 0, 0,
		0, 0, 0, 0, 1, 28,
		0, 0, 0, 36, 104, 109,
		116, 120, 0, 0, 0, 0,
		0, 0, 1, 64, 0, 0,
		0, 12, 108, 111, 99, 97,
		0, 0, 0, 0, 0, 0,
		1, 76, 0, 0, 0, 8,
		109, 97, 120, 112, 0, 0,
		0, 0, 0, 0, 1, 84,
		0, 0, 0, 8, 0, 0,
		0, 1, 0, 3, 0, 1,
		0, 0, 0, 12, 0, 4,
		0, 32, 0, 0, 0, 4,
		0, 4, 0, 1, 0, 0,
		0, 66, 255, 255, 0, 0,
		0, 65, 255, 255, 255, 192,
		0, 1, 0, 0, 0, 0,
		0, 1, 0, 100, 0, 100,
		2, 188, 2, 188, 0, 3,
		0, 0, 1, 1, 1, 1,
		0, 100, 0, 0, 2, 88,
		0, 0, 0, 100, 2, 88,
		0, 0, 253, 168, 255, 255,
		0, 100, 0, 100, 6, 164,
		3, 32, 0, 43, 0, 1,
		3, 232, 0, 0, 64, 0,
		0, 2, 0, 1, 0, 100,
		0, 1, 0, 0, 0, 0,
		0, 0, 0, 0, 0, 0,
		95, 15, 60, 245, 0, 0,
		4, 0, 0, 0, 0, 0,
		0, 0, 0, 0, 0, 0,
		0, 0, 0, 0, 0, 0,
		0, 100, 0, 100, 6, 164,
		3, 32, 0, 0, 0, 8,
		0, 2, 0, 0, 0, 0,
		0, 0, 0, 1, 0, 0,
		3, 32, 255, 56, 0, 0,
		7, 8, 0, 0, 0, 0,
		0, 0, 0, 0, 0, 0,
		0, 0, 0, 0, 0, 0,
		0, 0, 0, 0, 0, 0,
		0, 3, 0, 0, 0, 0,
		3, 32, 0, 100, 7, 8,
		0, 100, 0, 0, 0, 0,
		0, 17, 0, 30, 0, 0,
		80, 0, 0, 3, 0, 0,
	]
	out := []u8{len: src.len}
	for i := 0; i < src.len; i++ {
		out[i] = u8(src[i])
	}
	return out
}

fn test_font_ttf_composite_glyph() {
	data := composite_ttf()
	loaded_font := font.load_from_bytes(data, context.@allocator) or { panic(err.msg()) }
	assert loaded_font.glyph_index(66) == 2
	g := loaded_font.rasterize(66, 64.0, context.@allocator) or { panic(err.msg()) }
	assert g.w >= 100 && g.w <= 106
	assert g.h >= 43 && g.h <= 48
	assert int(g.alpha_at(18, 18)) == 255
	assert int(g.alpha_at(18, 42)) == 0
	assert int(g.alpha_at(81, 25)) == 255
	assert int(g.alpha_at(81, 2)) == 0
	assert int(g.alpha_at(50, 20)) == 0
	g.free()
	loaded_font.free()
	data.free()
}

fn load_error_without_leak(data []u8) string {
	leak_allocator := leak.make_allocator()
	loaded_font := font.load_from_bytes(data, leak_allocator.allocator()) or {
		assert leak_allocator.ok(), leak_allocator.summary(context.temp_allocator)
		return err.msg()
	}
	loaded_font.free()
	assert false, 'the font loaded without an error'
	return ''
}

fn test_font_ttf_unknown_glyph_offset_format() {
	data := tiny_ttf()
	glyph_offset_format_offset :: 204 + 50
	assert binary.read_be_u16(data, glyph_offset_format_offset) == u16(1)
	binary.write_be_u16(&data, glyph_offset_format_offset, 2)
	assert load_error_without_leak(data).contains('unknown glyph offset format 2')
	data.free()
}

fn test_font_ttf_truncated_head() {
	data := tiny_ttf()
	head_table_offset :: 52
	assert binary.read_be_u32(data, head_table_offset) == u32(204)
	binary.write_be_u32(&data, head_table_offset, u32(data.len - 10))
	assert load_error_without_leak(data).contains('truncated `head` table')
	data.free()
}
