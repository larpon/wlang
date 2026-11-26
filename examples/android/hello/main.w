// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Clears the activity window with a color that changes on each touch and logs touches to logcat.
// Build the library of an APK with:
//   wlang -shared -os android -arch arm64 -o hello.c examples/android/hello/main.w
$import gfx
$import os.input

c_colors :: [4]gfx.Color{gfx.rgb(30, 60, 120), gfx.rgb(140, 40, 60), gfx.rgb(40, 120, 70), gfx.rgb(200, 160, 40)}

fn main() {
	ctx := gfx.new() or { panic(err.msg()) }
	window := ctx.make_window(sample_count: 1) or {
		println('hello: no window: ${err.msg()}')
		ctx.free()
		return
	}
	color_index := 0
	event := input.Event{}
	for !ctx.window_should_close(window) {
		for ctx.poll_event(&event) {
			if event.type == .resize {
				println('hello: window is ${int(event.x)}x${int(event.y)}'@(context.temp_allocator))
			}
			if event.type == .touch_down || event.type == .mouse_down {
				color_index = (color_index + 1) % c_colors.len
				println('hello: touch ${event.num} at ${event.x}, ${event.y}'@(context.temp_allocator))
			}
		}
		target := ctx.window_image(window) or { break }
		ctx.begin_pass(target: target, clear_color: c_colors[color_index]) or { panic(err.msg()) }
		ctx.end_pass()
		ctx.commit()
		ctx.present(window) or { println('hello: ${err.msg()}') }
	}
	ctx.close_window(window)
	ctx.free()
	println('hello: done')
}
