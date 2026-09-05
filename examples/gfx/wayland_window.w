// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Opens a Wayland window and renders a few frames of a rotating triangle:
//   cmd/wlang -b c run examples/gfx/wayland_window.w

$import gfx
$import os.input
$import time

c_frame_count :: 4

fn main() {
	ctx := gfx.new() or { panic(err.msg()) }
	window := ctx.make_window(width: 128, height: 96, title: 'W gfx', sample_count: 4) or {
		println('no Wayland compositor: skipping (${err.msg()})')
		ctx.free()
		return
	}
	target := ctx.window_image(window) or { panic(err.msg()) }

	vertices := [
		f32(-0.8), -0.8, 1.0, 0.2, 0.1, 1.0,
		0.8, -0.8, 0.1, 1.0, 0.2, 1.0,
		0.0, 0.8, 0.2, 0.1, 1.0, 1.0,
	]
	vertex_buffer := ctx.make_buffer(size: vertices.len * 4, data: vertices.data) or { panic(err.msg()) }
	vertices.free()
	shader := ctx.make_shader() or { panic(err.msg()) }
	pipeline := ctx.make_pipeline(shader: shader, layout: [gfx.pos2(), gfx.col4()]) or { panic(err.msg()) }

	event := input.Event{}
	run_time := time.new_stopwatch()
	running := true
	for frame := 0; running && frame < c_frame_count && !ctx.window_should_close(window); frame++ {
		$if @d.auto_quit {
			if run_time.elapsed().seconds() >= f64(@d.auto_quit) {
				break
			}
		}
		ctx.begin_pass(target: target, clear_color: gfx.rgb(u8(20 + (frame * 2)), 20, 40)) or {
			panic(err.msg())
		}
		ctx.apply_pipeline(pipeline)
		ctx.apply_bindings(vertex_buffer: vertex_buffer)
		ctx.apply_uniforms(mvp: gfx.mat4_rotate(gfx.vec3(0.0, 0.0, 1.0), f32(frame) * 0.05))
		ctx.draw(0, 3)
		ctx.set_color(gfx.rgb(255, 255, 255))
		ctx.draw_rect(4, 4, 120, 88)
		ctx.end_pass()
		ctx.commit()
		ctx.present(window) or { panic(err.msg()) }
		for ctx.poll_event(&event) {
			if event.type == .window_close {
				running = false
			}
		}
	}
	ctx.destroy_pipeline(pipeline)
	ctx.destroy_shader(shader)
	ctx.destroy_buffer(vertex_buffer)
	ctx.close_window(window)
	ctx.free()
	println('ok')
}
