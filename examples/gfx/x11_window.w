// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Opens a window on the pure W X11 backend and renders a few frames, run under an X server:
//   DISPLAY=:99 cmd/wlang -b c -d gfx_window=x11 run examples/gfx/x11_window.w

$import gfx
$import os.input
$import time

c_frame_count :: 4

fn main() {
	ctx := gfx.new() or { panic(err.msg()) }
	window := ctx.make_window(width: 128, height: 96, title: 'W gfx x11') or {
		println('no X server: skipping (${err.msg()})')
		ctx.free()
		return
	}
	target := ctx.window_image(window) or { panic(err.msg()) }
	event := input.Event{}
	run_time := time.new_stopwatch()
	running := true
	for frame := 0; running && frame < c_frame_count && !ctx.window_should_close(window); frame++ {
		$if @d.auto_quit {
			if run_time.elapsed().seconds() >= f64(@d.auto_quit) {
				break
			}
		}
		ctx.begin_pass(target: target, clear_color: gfx.rgb(u8(30 + (frame * 20)), 40, 80)) or {
			panic(err.msg())
		}
		ctx.set_color(gfx.rgb(255, 220, 0))
		ctx.fill_rect(10, 10, 108, 76)
		ctx.set_color(gfx.rgb(200, 0, 0))
		ctx.draw_line(0, 0, 127, 95)
		ctx.end_pass()
		ctx.commit()
		ctx.present(window) or { panic('present: ${err.msg()}') }
		for ctx.poll_event(&event) {
			if event.type == .window_close {
				running = false
			}
		}
	}
	ctx.close_window(window)
	ctx.free()
	println('x11 ok')
}
