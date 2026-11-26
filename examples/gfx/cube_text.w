// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// A slowly rotating 3D cube with `gfx.font` text on its faces, in a window or in the terminal:
//   wlang -b c -d gfx_backend=gl run examples/gfx/cube_text.w [--terminal] [--no-vsync] [--auto-quit N]
// ESC or closing the window quits. Without `-d gfx_backend=gl` it runs on the software renderer,
// without `-b c` on the VM at a few frames per second.

$import gfx
$import gfx.font
$import gfx.paint
$import os.font as system_font
$import os.input
$import time

// the VM interprets the software rasterizer pixel by pixel, so it gets a smaller window
c_window_width :: $if @backend.vm {
	320
} $else {
	800
}
c_window_height :: $if @backend.vm {
	240
} $else {
	600
}
c_terminal_width :: 128
c_terminal_height :: 72
c_terminal_max_frames :: 120
c_terminal_default_seconds :: 10.0
c_terminal_fps :: 30.0
c_label_texture_size :: 128
c_label_text_color :: gfx.rgb(30, 34, 56)
c_radians_per_second :: f32(0.35)

c_auto_quit_seconds :: $if @d.auto_quit { // run length set with `-d auto_quit=N`, `0` runs until quit
	f64(@d.auto_quit)
} $else {
	0.0
}

struct App {
	ctx                &gfx.Context
	input_state        &input.Input
	text_font          &font.Font
	target             gfx.Image
	painter            &paint.Painter // for painting FPS text
	image_device       &paint.ImageDevice // `nil` in terminal
	term_device        &paint.TermDevice // `nil` in window
	label_texture      gfx.Image
	label_sampler      gfx.Sampler
	vertex_buffer      gfx.Buffer
	index_buffer       gfx.Buffer
	shader             gfx.Shader
	pipeline           gfx.Pipeline
	fps_text_size      f32 = 16.0
	run_seconds        f64 = c_auto_quit_seconds
	is_vsync           bool = true
	run_time           time.StopWatch
	fps_interval       time.StopWatch
	frames_in_interval int
	fps                int
}

// cube_vertices returns 24 vertices (x y z r g b a u v), 4 per face in one tint each.
// Every face maps the whole texture upright.
fn cube_vertices() []f32 {
	return [
		f32(-1.0), -1.0, 1.0, 0.95, 0.45, 0.35, 1.0, 0.0, 1.0,
		1.0, -1.0, 1.0, 0.95, 0.45, 0.35, 1.0, 1.0, 1.0,
		1.0, 1.0, 1.0, 0.95, 0.45, 0.35, 1.0, 1.0, 0.0,
		-1.0, 1.0, 1.0, 0.95, 0.45, 0.35, 1.0, 0.0, 0.0,
		1.0, -1.0, -1.0, 1.0, 0.7, 0.3, 1.0, 0.0, 1.0,
		-1.0, -1.0, -1.0, 1.0, 0.7, 0.3, 1.0, 1.0, 1.0,
		-1.0, 1.0, -1.0, 1.0, 0.7, 0.3, 1.0, 1.0, 0.0,
		1.0, 1.0, -1.0, 1.0, 0.7, 0.3, 1.0, 0.0, 0.0,
		1.0, -1.0, 1.0, 0.4, 0.85, 0.5, 1.0, 0.0, 1.0,
		1.0, -1.0, -1.0, 0.4, 0.85, 0.5, 1.0, 1.0, 1.0,
		1.0, 1.0, -1.0, 0.4, 0.85, 0.5, 1.0, 1.0, 0.0,
		1.0, 1.0, 1.0, 0.4, 0.85, 0.5, 1.0, 0.0, 0.0,
		-1.0, -1.0, -1.0, 0.35, 0.75, 0.9, 1.0, 0.0, 1.0,
		-1.0, -1.0, 1.0, 0.35, 0.75, 0.9, 1.0, 1.0, 1.0,
		-1.0, 1.0, 1.0, 0.35, 0.75, 0.9, 1.0, 1.0, 0.0,
		-1.0, 1.0, -1.0, 0.35, 0.75, 0.9, 1.0, 0.0, 0.0,
		-1.0, 1.0, 1.0, 0.95, 0.9, 0.45, 1.0, 0.0, 1.0,
		1.0, 1.0, 1.0, 0.95, 0.9, 0.45, 1.0, 1.0, 1.0,
		1.0, 1.0, -1.0, 0.95, 0.9, 0.45, 1.0, 1.0, 0.0,
		-1.0, 1.0, -1.0, 0.95, 0.9, 0.45, 1.0, 0.0, 0.0,
		-1.0, -1.0, -1.0, 0.7, 0.5, 0.95, 1.0, 0.0, 1.0,
		1.0, -1.0, -1.0, 0.7, 0.5, 0.95, 1.0, 1.0, 1.0,
		1.0, -1.0, 1.0, 0.7, 0.5, 0.95, 1.0, 1.0, 0.0,
		-1.0, -1.0, 1.0, 0.7, 0.5, 0.95, 1.0, 0.0, 0.0,
	]
}

fn cube_indices() []u16 {
	indices := []u16{cap: 36}
	for face := 0; face < 6; face++ {
		first :: u16(face * 4)
		indices << first
		indices << (first + 1)
		indices << (first + 2)
		indices << first
		indices << (first + 2)
		indices << (first + 3)
	}
	return indices
}

fn new_app(font_path string) !&App {
	ctx := gfx.new()!
	vertices := cube_vertices()
	indices := cube_indices()
	vertex_buffer :: ctx.make_buffer(size: vertices.len * 4, data: vertices.data)!
	index_buffer :: ctx.make_buffer(usage: .index, size: indices.len * 2, data: indices.data)!
	vertices.free()
	indices.free()
	shader :: ctx.make_shader()!
	app := &App{
		ctx:           ctx
		input_state:   input.new()!
		text_font:     font.load_from_file(font_path, context.@allocator)!
		painter:       nil
		image_device:  nil
		term_device:   nil
		label_sampler: ctx.make_sampler(
			mag_filter: .linear
			min_filter: .linear
			wrap_u:     .clamp_to_edge
			wrap_v:     .clamp_to_edge
		)!
		vertex_buffer: vertex_buffer
		index_buffer:  index_buffer
		shader:        shader
		pipeline:      ctx.make_pipeline(
			shader:        shader
			layout:        [gfx.pos3(), gfx.col4(), gfx.uv2()]
			depth_write:   true
			depth_compare: .less_equal
		)!
		run_time:      time.new_stopwatch()
		fps_interval:  time.new_stopwatch()
	}
	app.label_texture = app.make_label_texture()!
	return app
}

fn (a &App) free() {
	a.ctx.destroy_pipeline(a.pipeline)
	a.ctx.destroy_shader(a.shader)
	a.ctx.destroy_sampler(a.label_sampler)
	a.ctx.destroy_buffer(a.index_buffer)
	a.ctx.destroy_buffer(a.vertex_buffer)
	a.ctx.destroy_image(a.label_texture)
	a.text_font.free()
	a.input_state.free()
	a.ctx.free()
}

fn (a &App) draw_centered_text(text string, size f32, baseline int) {
	x :: (f32(c_label_texture_size) - a.text_font.text_width(text, size)) / 2.0
	a.text_font.draw_text(a.ctx, text, int(x), baseline, size: size, color: c_label_text_color)
}

fn (a &App) make_label_texture() !gfx.Image {
	texture := a.ctx.make_image(width: c_label_texture_size, height: c_label_texture_size)!
	a.ctx.begin_pass(target: texture, clear_color: gfx.rgb(150, 158, 185))!
	a.ctx.set_color(gfx.rgb(250, 250, 255))
	a.ctx.draw_rect(3, 3, c_label_texture_size - 6, c_label_texture_size - 6)
	a.draw_centered_text('W', f32(c_label_texture_size) * 0.5, int(f32(c_label_texture_size) * 0.66))
	a.draw_centered_text('graphics', f32(c_label_texture_size) * 0.15, int(f32(c_label_texture_size) * 0.86))
	a.ctx.end_pass()
	a.ctx.commit()
	return texture
}

// is_run_time_over returns `true` once `run_seconds` have passed, never if it is `0`.
fn (a &App) is_run_time_over() bool {
	return a.run_seconds > 0.0 && a.run_time.elapsed().seconds() >= a.run_seconds
}

// count_frame counts the frame and updates `fps` twice a second.
fn (a &App) count_frame() {
	a.frames_in_interval++
	interval_seconds :: a.fps_interval.elapsed().seconds()
	if interval_seconds >= 0.5 {
		a.fps = int((f64(a.frames_in_interval) / interval_seconds) + 0.5)
		a.frames_in_interval = 0
		a.fps_interval.restart()
	}
}

// frame draws the cube and the FPS text into `target`. The rotation follows the wall clock,
// so the cube spins at the same rate at any frame rate.
fn (a &App) frame() ! {
	width :: a.ctx.image_width(a.target)
	height :: a.ctx.image_height(a.target)
	angle :: f32(a.run_time.elapsed().seconds()) * c_radians_per_second
	model :: gfx.mat4_rotate(gfx.vec3(0.0, 1.0, 0.0), angle).mul(gfx.mat4_rotate(gfx.vec3(1.0, 0.0, 0.0), angle * 0.45))
	view :: gfx.mat4_look_at(gfx.vec3(0.0, 0.0, 4.6), gfx.vec3(0.0, 0.0, 0.0), gfx.vec3(0.0, 1.0, 0.0))
	projection :: gfx.mat4_perspective(f32(0.9), f32(width) / f32(height), f32(0.1), f32(20.0))

	a.ctx.begin_pass(target: a.target, clear_color: gfx.rgb(12, 14, 24))!
	a.ctx.apply_pipeline(a.pipeline)
	a.ctx.apply_bindings(
		vertex_buffer: a.vertex_buffer
		index_buffer:  a.index_buffer
		image:         a.label_texture
		sampler:       a.label_sampler
	)
	a.ctx.apply_uniforms(mvp: projection.mul(view).mul(model))
	a.ctx.draw(0, 36)

	a.ctx.end_pass()
	if a.term_device != nil {
		a.ctx.commit()
		a.term_device.copy_image(a.ctx, a.target)!
	}

	padding :: int(a.fps_text_size * 0.35)
	a.painter.begin(load: true)!
	a.painter.set_pen_color(gfx.rgb(230, 240, 255))
	a.painter.draw_text(padding, padding, 'FPS: ${a.fps}'@temp, size: a.fps_text_size)
	a.painter.end()
	a.count_frame()
}

// run_window renders into a desktop window until ESC or the window is closed.
// It falls back to `run_terminal` if there is no window system.
fn (a &App) run_window() {
	window := a.ctx.make_window(
		width:    c_window_width
		height:   c_window_height
		title:    'W gfx: text on a rotating cube'
		is_vsync: a.is_vsync
	) or {
		println('no window system (${err.msg()}): falling back to --terminal'@temp)
		a.run_terminal()
		return
	}
	a.target = a.ctx.window_image(window) or { panic(err.msg()) }
	a.image_device = paint.new_image_device(a.ctx, a.target, context.@allocator)
	a.painter = paint.new_painter(a.image_device.device())
	a.painter.set_font(a.text_font)
	a.fps_text_size = 18.0
	event := input.Event{}
	running := true
	for running && !a.ctx.window_should_close(window) && !a.is_run_time_over() {
		a.input_state.new_frame()
		for a.ctx.poll_event(&event) {
			a.input_state.push(event)
			if event.type == .window_close {
				running = false
			}
		}
		if a.input_state.key_pressed(.key_esc) {
			running = false
		}
		a.frame() or { panic(err.msg()) }
		a.ctx.present(window) or { panic(err.msg()) }
	}
	println('vsync: ${a.ctx.is_vsync(window)}, last measured ${a.fps} fps'@temp)
	a.painter.free()
	a.image_device.free()
	a.ctx.close_window(window)
}

// run_terminal renders the scene into the terminal as ANSI half-blocks for at most
// `c_terminal_max_frames` frames and `run_seconds`, `c_terminal_default_seconds` if unset.
fn (a &App) run_terminal() {
	a.fps_text_size = 2.0
	if a.run_seconds <= 0.0 {
		a.run_seconds = c_terminal_default_seconds
	}
	a.target = a.ctx.make_image(width: c_terminal_width, height: c_terminal_height) or { panic(err.msg()) }
	a.term_device = paint.new_term_device(c_terminal_width, c_terminal_height, .half_block, context.@allocator) or {
		panic(err.msg())
	}
	a.painter = paint.new_painter(a.term_device.device())
	print('\e[?25l') // hide the cursor
	for frame := 0; frame < c_terminal_max_frames && !a.is_run_time_over(); frame++ {
		frame_start_seconds :: a.run_time.elapsed().seconds()
		a.frame() or { panic(err.msg()) }
		ansi_frame := a.term_device.string(context.@allocator)
		print(ansi_frame)
		context.@allocator.free(ansi_frame.str)
		if frame < c_terminal_max_frames - 1 {
			print('\e[${c_terminal_height / 2}A'@temp) // move the cursor back up over the frame
		}
		seconds_left :: (1.0 / c_terminal_fps) - (a.run_time.elapsed().seconds() - frame_start_seconds)
		if seconds_left > 0.0 {
			time.sleep(time.Duration(i64(seconds_left * 1000000000.0)))
		}
	}
	print('\e[?25h')
	a.painter.free()
	a.term_device.free()
	a.ctx.destroy_image(a.target)
}

// parse_seconds returns `text` as a whole number of seconds, or `-1` if it is not one.
fn parse_seconds(text string) int {
	if text.len == 0 {
		return -1
	}
	seconds := 0
	for i := 0; i < int(text.len); i++ {
		digit :: int(text[i]) - int(`0`)
		if digit < 0 || digit > 9 {
			return -1
		}
		seconds = (seconds * 10) + digit
	}
	return seconds
}

fn main() {
	font_path :: system_font.default(filter: system_font.filter_fn_is_ttf, allocator: context.temp_allocator) or {
		panic(err.msg())
	}
	is_terminal := false
	is_vsync := true
	run_seconds := c_auto_quit_seconds
	args :: arguments(context.temp_allocator)
	for i := 0; i < args.len; i++ {
		if args[i] == '--terminal' {
			is_terminal = true
		}
		if args[i] == '--no-vsync' {
			is_vsync = false
		}
		if args[i] == '--auto-quit' && i + 1 < args.len {
			seconds :: parse_seconds(args[i + 1])
			if seconds < 0 {
				println('--auto-quit wants a whole number of seconds, got `${args[i + 1]}`'@temp)
				return
			}
			run_seconds = f64(seconds)
		}
	}
	app := new_app(font_path) or { panic(err.msg()) }
	app.run_seconds = run_seconds
	app.is_vsync = is_vsync
	if is_terminal {
		app.run_terminal()
	} else {
		app.run_window()
	}
	app.free()
}
