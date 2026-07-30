// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Draws the W logo as an indexed sprite, inspired much like the way an Amiga would have done it.
// Th art is one character per pixel and a small palette that makes up the image data
//
// Controls:
//  ESC : quit
//
// Knobs:
//  cmd/wlang -d auto_quit=5 run ... // exit after N seconds
$import sdl
$import mem

win_w :: 320
win_h :: 200
scale :: 3

// The W logo, 26 x 16: bevel strokes, outlined, with a sparkle
logo_art :: [
	'.ooooo.......a.......ooooo',
	'.ohmsoo.....aaa.....oohmso',
	'.ohmmso......a......ohmmso',
	'.oohmso.............ohmsoo',
	'..ohmsoo...ooooo...oohmso.',
	'..oohmso..oohmsoo..ohmsoo.',
	'...ohmsoo.ohmmmso.oohmso..',
	'...ohmmsooohmmmsooohmmso..',
	'...oohmsoohmsohmsoohmsoo..',
	'....ohmsohmmsohmmsohmso...',
	'....oohmmmmsooohmmmmsoo...',
	'.....ohmmmsoo.oohmmmso....',
	'.....ohmmmso...ohmmmso....',
	'.....oohmsoo...oohmsoo....',
	'......ooooo.....ooooo.....',
	'..........................',
]

// Char to palette index
sprite_keys :: '.ohmsa'

// Four bytes per colour: red, green, blue, alpha:
// 0 `.` transparent   1 `o` outline   2 `h` highlight
// 3 `m` body          4 `s` shadow    5 `a` sparkle
sprite_palette :: [
	u8(0), 0, 0, 0,
	18, 22, 34, 255,
	146, 208, 255, 255,
	58, 118, 214, 255,
	28, 58, 126, 255,
	244, 208, 96, 255,
]

struct Sprite {
	tex &sdl.SDL_Texture
	w   int
	h   int
}

fn sprite_from_indexed(ren &sdl.SDL_Renderer, w int, h int, pixels &u8, palette []u8) Sprite {
	empty :: Sprite{
		tex: nil
		w:   0
		h:   0
	}
	if w <= 0 || h <= 0 {
		return empty
	}
	surface :: sdl.create_surface_from(w, h, sdl.pixelformat_index8, pixels, w)
	if surface == nil {
		return empty
	}
	sdl_palette :: sdl.create_surface_palette(surface)
	if sdl_palette == nil {
		sdl.destroy_surface(surface)
		return empty
	}

	colors :: int(palette.len) / 4
	raw :: mem.malloc(usize(colors * 4))
	bytes :: &u8(raw)
	for i := 0; i < colors * 4; i++ {
		bytes[i] = palette[i]
	}

	sdl_colors :&sdl.SDL_Color: raw
	sdl.set_palette_colors(sdl_palette, sdl_colors, 0, colors)

	sdl.set_surface_color_key(surface, true, 0)
	tex :: sdl.create_texture_from_surface(ren, surface)

	sdl.destroy_surface(surface)
	mem.free(raw)
	if tex == nil {
		return empty
	}
	sdl.set_texture_scale_mode(tex, sdl.scalemode_nearest)
	return Sprite{
		tex: tex
		w:   w
		h:   h
	}
}

fn sprite_from_art(ren &sdl.SDL_Renderer, art []string, keys string, palette []u8) Sprite {
	empty :: Sprite{
		tex: nil
		w:   0
		h:   0
	}
	h :: int(art.len)
	if h == 0 {
		return empty
	}
	w :: int(art[0].len)
	if w == 0 {
		return empty
	}
	raw :: mem.malloc(usize(w * h))
	pixels :: &u8(raw)
	for y := 0; y < h; y++ {
		row :: art[y]
		for x := 0; x < w; x++ {
			pixels[y * w + x] = if x < int(row.len) { palette_index(keys, row[x]) } else { u8(0) }
		}
	}
	sprite :: sprite_from_indexed(ren, w, h, pixels, palette)
	mem.free(raw)
	return sprite
}

fn palette_index(keys string, ch u8) u8 {
	for i := 0; i < int(keys.len); i++ {
		if keys[i] == ch {
			return u8(i)
		}
	}
	return 0
}

fn (s Sprite) draw(ren &sdl.SDL_Renderer, x f32, y f32) {
	s.draw_scaled(ren, x, y, f32(s.w), f32(s.h))
}

fn (s Sprite) draw_scaled(ren &sdl.SDL_Renderer, x f32, y f32, w f32, h f32) {
	if s.tex == nil {
		return
	}
	dst :: sdl.SDL_FRect{
		x: x
		y: y
		w: w
		h: h
	}
	sdl.render_texture(ren, s.tex, nil, &dst)
}

fn (s Sprite) free() {
	if s.tex != nil {
		sdl.destroy_texture(s.tex)
	}
}

fn main() {
	if !sdl.init(sdl.init_video) {
		panic('SDL_Init failed')
	}
	win :&sdl.SDL_Window: nil
	ren :&sdl.SDL_Renderer: nil
	if !sdl.create_window_and_renderer(c'W indexed sprite', win_w * scale, win_h * scale, 0, &win, &ren) {
		panic('SDL_CreateWindowAndRenderer failed')
	}
	sdl.set_render_scale(ren, f32(scale), f32(scale))

	logo :: sprite_from_art(ren, logo_art, sprite_keys, sprite_palette)
	if logo.tex == nil {
		panic('could not build sprite texture')
	}
	println('sprite ${logo.w}x${logo.h} uploaded')

	sdl.show_window(win)

	event_buf :: mem.malloc(usize(sdl.event_size))
	keys :: sdl.get_keyboard_state(nil)
	should_quit := false
	frame := 0
	$if @d.auto_quit {
		start_ticks := sdl.get_ticks()
	}
	for {
		$if @d.auto_quit {
			if f32(sdl.get_ticks() - start_ticks) >= f32(@d.auto_quit) * 1000.0 {
				break
			}
		}
		sdl.pump_events()
		for sdl.poll_event(event_buf) {
			if $to.<u32>(event_buf) == sdl.event_quit {
				should_quit = true
			}
		}
		if should_quit || keys[sdl.scancode_escape] > 0 {
			break
		}
		sdl.set_render_draw_color(ren, 40, 42, 56, 255)
		sdl.render_clear(ren)

		x :: f32(20 + (frame % 120))
		logo.draw(ren, x, 60.0)
		logo.draw_scaled(ren, 120.0, 110.0, f32(logo.w) * 4.0, f32(logo.h) * 4.0)

		sdl.render_present(ren)
		sdl.delay(16)
		frame++
	}

	mem.free(event_buf)
	logo.free()
	sdl.destroy_renderer(ren)
	sdl.destroy_window(win)
	sdl.quit()
}
