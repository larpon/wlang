// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import sdl

struct Sprite {
	tex &sdl.Texture
	w   int
	h   int
}

fn no_sprite() Sprite {
	return Sprite{
		tex: nil
		w:   0
		h:   0
	}
}

sprite_key_index :: 0

sky_key_index :: 1

no_key :: -1

fn make_sprite(ren &sdl.Renderer, w int, h int, pixels &u8, palette []u8) Sprite {
	return upload_indices(ren, w, h, pixels, palette, sprite_key_index)
}

fn upload_indices(ren &sdl.Renderer, w int, h int, pixels &u8, palette []u8, key int) Sprite {
	colors :: int(palette.len) / 4

	sprite := no_sprite()
	surface :: sdl.create_surface_from(w, h, sdl.pixelformat_index8, pixels, w)
	if surface != nil {
		sdl_palette :: sdl.create_surface_palette(surface)
		if sdl_palette != nil {
			sdl.set_palette_colors(sdl_palette, &sdl.Color(palette.data), 0, colors)
			if key != no_key {
				sdl.set_surface_color_key(surface, true, u32(key))
			}
			tex :: sdl.create_texture_from_surface(ren, surface)
			if tex != nil {
				sdl.set_texture_scale_mode(tex, sdl.scalemode_nearest)
				sprite = Sprite{
					tex: tex
					w:   w
					h:   h
				}
			}
		}
		sdl.destroy_surface(surface)
	}
	if sprite.tex == nil {
		eprintln('dogfight: sprite upload failed')
	}
	return sprite
}

fn (s &Sprite) draw(ren &sdl.Renderer, x f32, y f32) {
	if s.tex == nil {
		return
	}
	dst :: sdl.FRect{
		x: x
		y: y
		w: f32(s.w)
		h: f32(s.h)
	}
	sdl.render_texture(ren, s.tex, nil, &dst)
}

fn (s &Sprite) free() {
	if s.tex != nil {
		sdl.destroy_texture(s.tex)
	}
}
