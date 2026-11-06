// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Draws the W logo as an indexed sprite, inspired much like the way an Amiga would have done it.
// Art is one character per pixel and a small palette that makes up the image data

// wlang -b c -prod run examples/gfx/indexed_sprite.w
// NOTE: Without `-prod`, the software renderer is likely too slow...
//
// Controls:
//  ESC : quit
//
// Knobs:
//  cmd/wlang -d auto_quit=5 run ... // exit after N seconds
$import gfx
$import os.input
$import time

win_w :: 320
win_h :: 200
scale :: 3
steps_per_second :: 60 // animation steps, the rate of the SDL version's 16 ms frames

logo_rows :: 16
palette_colors :: 6
palette_bytes :: palette_colors * 4 // red, green, blue and alpha per color

// The W logo, 26 x 16: bevel strokes, outlined, with a sparkle
logo_art :[logo_rows]string: [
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

// Four bytes per color: red, green, blue, alpha:
// 0 `.` transparent   1 `o` outline   2 `h` highlight
// 3 `m` body          4 `s` shadow    5 `a` sparkle
sprite_palette :[palette_bytes]u8: [
	0, 0, 0, 0,
	18, 22, 34, 255,
	146, 208, 255, 255,
	58, 118, 214, 255,
	28, 58, 126, 255,
	244, 208, 96, 255,
]

// Two triangles over the unit square, x y u v per vertex
quad_vertices :[24]f32: [
	0.0, 0.0, 0.0, 0.0,
	1.0, 0.0, 1.0, 0.0,
	1.0, 1.0, 1.0, 1.0,
	0.0, 0.0, 0.0, 0.0,
	1.0, 1.0, 1.0, 1.0,
	0.0, 1.0, 0.0, 1.0,
]

struct Sprite {
	tex gfx.Image
	w   int
	h   int
}

struct SpriteRenderer {
	ctx        &gfx.Context
	quad       gfx.Buffer
	shader     gfx.Shader
	pipeline   gfx.Pipeline
	sampler    gfx.Sampler
	projection gfx.Mat4
}

fn make_sprite_renderer(ctx &gfx.Context) !SpriteRenderer {
	quad :: ctx.make_buffer(size: quad_vertices.len * 4, data: &quad_vertices[0])!
	shader :: ctx.make_shader()!
	return SpriteRenderer{
		ctx:        ctx
		quad:       quad
		shader:     shader
		pipeline:   ctx.make_pipeline(shader: shader, layout: [gfx.pos2(), gfx.uv2()])!
		sampler:    ctx.make_sampler(wrap_u: .clamp_to_edge, wrap_v: .clamp_to_edge)!
		projection: gfx.mat4_ortho(0.0, f32(win_w), f32(win_h), 0.0, -1.0, 1.0)
	}
}

fn (r &SpriteRenderer) free() {
	r.ctx.destroy_sampler(r.sampler)
	r.ctx.destroy_pipeline(r.pipeline)
	r.ctx.destroy_shader(r.shader)
	r.ctx.destroy_buffer(r.quad)
}

fn (r &SpriteRenderer) sprite_from_indexed(w int, h int, pixels []u8, palette &[palette_bytes]u8) !Sprite {
	if w <= 0 || h <= 0 {
		return error('sprite has no pixels')
	}
	rgba := []u8{len: w * h * 4}
	for i := 0; i < w * h; i++ {
		color_offset :: int(pixels[i]) * 4
		for channel := 0; channel < 4; channel++ {
			rgba[(i * 4) + channel] = palette[color_offset + channel]
		}
	}
	tex :: r.ctx.make_image(width: w, height: h, usage: .dynamic)!
	r.ctx.update_image(tex, rgba) or {
		rgba.free()
		r.ctx.destroy_image(tex)
		return err
	}
	rgba.free()
	return Sprite{
		tex: tex
		w:   w
		h:   h
	}
}

fn (r &SpriteRenderer) sprite_from_art(art &[logo_rows]string, keys string, palette &[palette_bytes]u8) !Sprite {
	h :: int(art.len)
	w :: int(art[0].len)
	pixels := []u8{len: w * h}
	for y := 0; y < h; y++ {
		row :: art[y]
		for x := 0; x < w; x++ {
			pixels[y * w + x] = if x < int(row.len) { palette_index(keys, row[x]) } else { u8(0) }
		}
	}
	sprite :: r.sprite_from_indexed(w, h, pixels, palette) or {
		pixels.free()
		return err
	}
	pixels.free()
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

fn (r &SpriteRenderer) draw(s Sprite, x f32, y f32) {
	r.draw_scaled(s, x, y, f32(s.w), f32(s.h))
}

fn (r &SpriteRenderer) draw_scaled(s Sprite, x f32, y f32, w f32, h f32) {
	model :: gfx.mat4_translate(gfx.vec3(x, y, 0.0)).mul(gfx.mat4_scale(gfx.vec3(w, h, 1.0)))
	r.ctx.apply_pipeline(r.pipeline)
	r.ctx.apply_bindings(vertex_buffer: r.quad, image: s.tex, sampler: r.sampler)
	r.ctx.apply_uniforms(mvp: r.projection.mul(model))
	r.ctx.draw(0, 6)
}

fn (r &SpriteRenderer) free_sprite(s Sprite) {
	r.ctx.destroy_image(s.tex)
}

fn main() {
	ctx := gfx.new() or { panic(err.msg()) }
	window := ctx.make_window(width: win_w * scale, height: win_h * scale, title: 'W indexed sprite') or {
		println('no window system: skipping (${err.msg()})')
		ctx.free()
		return
	}
	target := ctx.window_image(window) or { panic(err.msg()) }
	renderer := make_sprite_renderer(ctx) or { panic(err.msg()) }

	logo :: renderer.sprite_from_art(&logo_art, sprite_keys, &sprite_palette) or {
		panic('could not build sprite texture: ${err.msg()}')
	}
	println('sprite ${logo.w}x${logo.h} uploaded')

	input_state := input.new() or { panic(err.msg()) }
	event := input.Event{}
	should_quit := false
	run_time := time.new_stopwatch()
	for !ctx.window_should_close(window) {
		$if @d.auto_quit {
			if run_time.elapsed().seconds() >= f64(@d.auto_quit) {
				break
			}
		}
		input_state.new_frame()
		for ctx.poll_event(&event) {
			input_state.push(event)
			if event.type == .window_close {
				should_quit = true
			}
		}
		if should_quit || input_state.key_down(.key_esc) {
			break
		}
		ctx.begin_pass(target: target, clear_color: gfx.rgb(40, 42, 56)) or { panic(err.msg()) }

		step :: int(run_time.elapsed().seconds() * f64(steps_per_second))
		x :: f32(20 + (step % 120))
		renderer.draw(logo, x, 60.0)
		renderer.draw_scaled(logo, 120.0, 110.0, f32(logo.w) * 4.0, f32(logo.h) * 4.0)

		ctx.end_pass()
		ctx.commit()
		ctx.present(window) or { panic(err.msg()) }
	}

	renderer.free_sprite(logo)
	renderer.free()
	input_state.free()
	ctx.close_window(window)
	ctx.free()
}
