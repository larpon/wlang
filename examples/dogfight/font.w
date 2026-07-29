// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import sdl
font_chars :: ' !"()*+,-./0123456789:;?ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz'

// font_glyphs (one 8x8 glyph per `font_chars` entry)
// NOTE: `font_chars.len`, extra glyphs in `font_chars`, that does not have an entry in this array is a compile error
font_glyphs :: [font_chars.len]string{
	'0000000000000000',
	'3030303030003000',
	'6C6C000000000000',
	'1830303030301800',
	'3018181818183000',
	'0028107C10280000',
	'0010107C10100000',
	'0000000000303060',
	'0000007C00000000',
	'0000000000303000',
	'0604081020406000',
	'38444C5464443800',
	'1030501010107800',
	'3844040810207C00',
	'7804081804443800',
	'081828487C080800',
	'7C40780404443800',
	'3844407844443800',
	'7C04081020202000',
	'3844443844443800',
	'3844443C04443800',
	'0030300030300000',
	'0030300030306000',
	'3844040810001000',
	'103844447C444400',
	'7844447844447800',
	'3844404040443800',
	'7844444444447800',
	'7C40407840407C00',
	'7C40407840404000',
	'3844404C44443800',
	'4444447C44444400',
	'3810101010103800',
	'1C08080808483000',
	'4448506050484400',
	'4040404040407C00',
	'446C545444444400',
	'446454544C444400',
	'3844444444443800',
	'7844447840404000',
	'3844444454483400',
	'7844447850484400',
	'3844403804443800',
	'7C10101010101000',
	'4444444444443800',
	'4444444444281000',
	'44444454546C4400',
	'4444281028444400',
	'4444281010101000',
	'7C04081020407C00',
	'00003C043C443C00',
	'4040784444447800',
	'0000384440443800',
	'08083C4444443C00',
	'000038447C403800',
	'1824207820202000',
	'00003C44443C0438',
	'4040784444444400',
	'1000301010103800',
	'0800180808084830',
	'4040485060504800',
	'3010101010103800',
	'0000685454444400',
	'0000784444444400',
	'0000384444443800',
	'0000784444784040',
	'00003C44443C0808',
	'00005C6040404000',
	'00003C4038047800',
	'2020782020241800',
	'0000444444443C00',
	'0000444444281000',
	'0000445454542800',
	'0000442810284400',
	'00004444443C0438',
	'00007C0810207C00',
}

fn hex_nibble(ch u8) u8 {
	if ch >= u8(48) && ch <= u8(57) {
		return ch - u8(48)
	}
	if ch >= u8(65) && ch <= u8(70) {
		return ch - u8(65) + u8(10)
	}
	if ch >= u8(97) && ch <= u8(102) {
		return ch - u8(97) + u8(10)
	}
	return 0
}

fn glyph_row(ch u8, row int) u8 {
	if row < 0 || row > 7 {
		return 0
	}
	idx := -1
	for i := 0; i < int(font_chars.len); i++ {
		if font_chars[i] == ch {
			idx = i
			break
		}
	}
	if idx < 0 {
		return 0
	}
	hex :: font_glyphs[idx]
	return hex_nibble(hex[row * 2]) * u8(16) + hex_nibble(hex[row * 2 + 1])
}

glyph_pitch :: 8

text_cols :: screen_w / glyph_pitch

fn centre_x(n int) int {
	c :: (text_cols - n) / 2
	if c < 0 {
		return 0
	}
	return c * glyph_pitch
}

fn text_at(ren &sdl.Renderer, x int, y int, s string, r u8, g u8, b u8) {
	set_color(ren, r, g, b)
	for i := 0; i < int(s.len); i++ {
		ch :: s[i]
		gx :: x + i * glyph_pitch
		if gx >= screen_w {
			return
		}
		if ch == u8(32) {
			continue
		}
		for row := 0; row < 8; row++ {
			bits :: glyph_row(ch, row)
			if bits == 0 {
				continue
			}
			col := 0
			for col < 8 {
				if (bits >> u8(7 - col)) & u8(1) == u8(0) {
					col = col + 1
					continue
				}
				run := 1
				for col + run < 8 && (bits >> u8(7 - col - run)) & u8(1) == u8(1) {
					run = run + 1
				}
				fill_rect(ren, f32(gx + col), f32(y + row), f32(run), 1.0)
				col = col + run
			}
		}
	}
}

fn text_centred(ren &sdl.Renderer, y int, s string, r u8, g u8, b u8) {
	text_at(ren, centre_x(int(s.len)), y, s, r, g, b)
}
