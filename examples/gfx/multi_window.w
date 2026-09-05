// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Two windows from one `gfx.Context`, a 3D pipeline draw in one and 2D primitives in the other.
// They ask to sit side by side, which needs X11 or a Wayland compositor with a placement protocol (KWin).
// Dragging with the left mouse button moves a window, ESC or closing a window quits:
//   cmd/wlang -b c run examples/gfx/multi_window.w

$import gfx
$import os.input
$import time

c_window_width :: 160
c_window_height :: 120
c_first_window_x :: 120
c_first_window_y :: 120
c_window_gap :: 40

// App carries the context, both windows and the triangle resources.
struct App {
	ctx           &gfx.Context
	window_3d     gfx.Window
	window_2d     gfx.Window
	target_3d     gfx.Image
	target_2d     gfx.Image
	vertex_buffer gfx.Buffer
	shader        gfx.Shader
	pipeline      gfx.Pipeline
	frame_count   int
}

fn new_app() !&App {
	ctx := gfx.new()!
	window_3d := ctx.make_window(
		width:        c_window_width
		height:       c_window_height
		x:            c_first_window_x
		y:            c_first_window_y
		title:        'W gfx 3D'
		sample_count: 4
	) or {
		ctx.free()
		return error('no compositor: ${err.msg()}'@error)
	}
	window_2d := ctx.make_window(
		width:  c_window_width
		height: c_window_height
		x:      c_first_window_x + c_window_width + c_window_gap
		y:      c_first_window_y
		title:  'W gfx 2D'
	)!

	vertices := [
		f32(-0.8), -0.8, 1.0, 0.2, 0.1, 1.0,
		0.8, -0.8, 0.1, 1.0, 0.2, 1.0,
		0.0, 0.8, 0.2, 0.1, 1.0, 1.0,
	]
	vertex_buffer := ctx.make_buffer(size: vertices.len * 4, data: vertices.data)!
	vertices.free()
	shader := ctx.make_shader()!
	return &App{
		ctx:           ctx
		window_3d:     window_3d
		window_2d:     window_2d
		target_3d:     ctx.window_image(window_3d)!
		target_2d:     ctx.window_image(window_2d)!
		vertex_buffer: vertex_buffer
		shader:        shader
		pipeline:      ctx.make_pipeline(shader: shader, layout: [gfx.pos2(), gfx.col4()])!
	}
}

fn (a &App) free() {
	a.ctx.destroy_pipeline(a.pipeline)
	a.ctx.destroy_shader(a.shader)
	a.ctx.destroy_buffer(a.vertex_buffer)
	a.ctx.close_window(a.window_2d)
	a.ctx.close_window(a.window_3d)
	a.ctx.free()
}

// start_window_move asks the window system to move the window with `window_id`, like a title bar drag.
// Wayland only allows it while the mouse button is held.
fn (a &App) start_window_move(window_id u32) {
	if window_id == a.window_3d.id {
		a.ctx.start_window_move(a.window_3d) or {}
	}
	if window_id == a.window_2d.id {
		a.ctx.start_window_move(a.window_2d) or {}
	}
}

fn (a &App) frame() ! {
	a.ctx.begin_pass(target: a.target_3d, clear_color: gfx.rgb(16, 16, 34))!
	a.ctx.apply_pipeline(a.pipeline)
	a.ctx.apply_bindings(vertex_buffer: a.vertex_buffer)
	a.ctx.apply_uniforms(mvp: gfx.mat4_rotate(gfx.vec3(0.0, 0.0, 1.0), f32(a.frame_count) * 0.06))
	a.ctx.draw(0, 3)
	a.ctx.end_pass()

	a.ctx.begin_pass(target: a.target_2d, clear_color: gfx.rgb(30, 16, 16))!
	a.ctx.set_color(gfx.rgb(255, 200, 40))
	a.ctx.fill_rect(10 + (a.frame_count % 100), 30, 40, 30)
	a.ctx.set_color(gfx.rgb(120, 220, 255))
	a.ctx.draw_line(0, 100, c_window_width - 1, 60 + ((a.frame_count * 2) % 40))
	a.ctx.draw_rect(4, 4, c_window_width - 8, c_window_height - 8)
	a.ctx.end_pass()

	a.ctx.commit()
	a.ctx.present(a.window_3d)!
	a.ctx.present(a.window_2d)!
	a.frame_count++
}

fn main() {
	app := new_app() or {
		println('skipping: ${err.msg()}'@temp)
		return
	}
	input_state := input.new() or { panic(err.msg()) }
	event := input.Event{}
	run_time := time.new_stopwatch()
	running := true
	for running && !app.ctx.window_should_close(app.window_3d) && !app.ctx.window_should_close(app.window_2d) {
		$if @d.auto_quit {
			if run_time.elapsed().seconds() >= f64(@d.auto_quit) {
				break
			}
		}
		app.frame() or { panic(err.msg()) }
		input_state.new_frame()
		for app.ctx.poll_event(&event) {
			input_state.push(event)
			if event.type == .window_close {
				running = false
			}
			if event.type == .mouse_down && event.button == .mouse_left {
				app.start_window_move(event.window)
			}
		}
		if input_state.key_pressed(.key_esc) {
			running = false
		}
	}
	input_state.free()
	app.free()
	println('multi-window ok')
}
