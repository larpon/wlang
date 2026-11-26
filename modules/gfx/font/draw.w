// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import gfx
$import mem

pub enum Encoding {
	utf8
	latin1
}

fn (e Encoding) sequence_len(first_byte u8) int {
	match e {
		.utf8 {
			return first_byte.utf8_char_len()
		}
		.latin1 {
			return 1
		}
	}
	panic('(${@code.file}:${@code.line}) unexpected encoding')
}

@[params]
pub struct DrawTextCfg {
	size      f32 = 16.0 // em size in pixels
	color     gfx.Color = gfx.Color{
		r: 255
		g: 255
		b: 255
		a: 255
	}
	encoding  Encoding = .utf8
	kerning   bool = true // apply kerning between glyphs
	allocator mem.Allocator // scratch for glyph rasterization, `context.temp_allocator` by default
}

@[params]
pub struct TextWidthCfg {
	encoding Encoding = .utf8
	kerning  bool = true // apply kerning between glyphs
}

// draw_text draws `text` with font `f` with baseline origin (`x`, `y`).
// draw_text returns "pen" x after last glyph.
pub fn (f &Font) draw_text(gfx_context &gfx.Context, text string, x int, y int, cfg DrawTextCfg) int {
	glyph_allocator :: __pick_allocator(cfg.allocator, context.temp_allocator)
	scale :: f.scale_for_pixels(cfg.size)
	pen_x := f32(x)
	saved_color :: gfx_context.color()
	kerning_run := KerningRun{}
	i := 0
	for i < int(text.len) {
		sequence_len :: cfg.encoding.sequence_len(text[i])
		glyph_id :: f.glyph_index(codepoint_at(text, i, sequence_len))
		if cfg.kerning {
			pen_x += f32(f.kerning_units_in_run(&kerning_run, glyph_id)) * scale
		}
		pen_x += f.draw_glyph(gfx_context, glyph_id, int(pen_x), y, cfg, glyph_allocator)
		i += sequence_len
	}
	gfx_context.set_color(saved_color)
	return int(pen_x)
}

// text_width returns the width of `text` at `size` in pixels (without drawing it).
pub fn (f &Font) text_width(text string, size f32, cfg TextWidthCfg) f32 {
	units := 0
	kerning_run := KerningRun{}
	i := 0
	for i < int(text.len) {
		sequence_len :: cfg.encoding.sequence_len(text[i])
		glyph_id :: f.glyph_index(codepoint_at(text, i, sequence_len))
		if cfg.kerning {
			units += f.kerning_units_in_run(&kerning_run, glyph_id)
		}
		units += f.glyph_advance_units(glyph_id)
		i += sequence_len
	}
	return f32(units) * f.scale_for_pixels(size)
}

// codepoint_at returns codepoint at `i` in `text` in `sequence_len` byte UTF-8, or U+FFFD if `text` ends before
// sequence does. A single byte is considered a `latin-1` codepoint.
fn codepoint_at(text string, i int, sequence_len int) int {
	if i + sequence_len > int(text.len) {
		return 0xfffd
	}
	return int(__utf8_decode(text.str, i, sequence_len))
}

fn (f &Font) draw_glyph(gfx_context &gfx.Context, glyph_id int, pen_x int, baseline_y int, cfg DrawTextCfg, glyph_allocator mem.Allocator) f32 {
	glyph := f.rasterize_glyph(glyph_id, cfg.size, glyph_allocator) or { return 0.0 }
	font_blit_glyph(gfx_context, glyph, pen_x, baseline_y, cfg.color)
	advance :: glyph.advance
	glyph.free()
	return advance
}

fn font_blit_glyph(gfx_context &gfx.Context, glyph Glyph, pen_x int, baseline_y int, color gfx.Color) {
	bitmap_x :: pen_x + glyph.left
	bitmap_y :: baseline_y - glyph.top
	for row := 0; row < glyph.h; row++ {
		for column := 0; column < glyph.w; column++ {
			glyph_alpha :: int(glyph.alpha[(row * glyph.w) + column])
			if glyph_alpha == 0 {
				continue
			}
			blended_alpha :: (glyph_alpha * int(color.a)) / 255
			gfx_context.set_color(gfx.rgba(color.r, color.g, color.b, u8(blended_alpha)))
			gfx_context.draw_point(bitmap_x + column, bitmap_y + row)
		}
	}
}
