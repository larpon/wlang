// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Opens a window at *compile time* and waits up to ~3 seconds for a mouse click inside.
// If clicked in time, the compile-time constant `clicked` become `true`. Runtime code then echo the result.
// Compile `w` with `-d code_what_time` to see that code actually run at compile time
$import gfx
$import gfx.font
$import os.font as system_font
$import os.input
$import time

win_width :: 480
win_height :: 120
text_msg :: 'Click here in time to win!'
text_size :: f32(14.0)

deadline :: $if @d.deadline { @d.deadline } $else { 3.0 }

// wait_for_click opens a small window and polls for a mouse button press for up to `deadline` seconds. Returns `true` if clicked in time.
fn wait_for_click() bool {
	ctx := gfx.new() or { panic(err.msg()) }
	window := ctx.make_window(width: win_width, height: win_height, title: 'Compile Time Execution Example') or {
		println('no window system: skipping (${err.msg()})')
		ctx.free()
		return false
	}
	target := ctx.window_image(window) or { panic(err.msg()) }
	font_path :: system_font.default(filter: system_font.filter_fn_is_ttf, allocator: context.temp_allocator)
	text_font := font.load_from_file(font_path, context.@allocator) or { panic(err.msg()) }
	text_width :: text_font.text_width(text_msg, text_size)
	text_baseline :: 100 + int(text_font.ascent_pixels(text_size))

	result := false
	event := input.Event{}
	run_time := time.new_stopwatch()
	for run_time.elapsed().seconds() < f64(deadline) && !ctx.window_should_close(window) {
		for ctx.poll_event(&event) {
			if event.type == .mouse_down {
				result = true
			}
		}
		if result {
			break
		}
		ctx.begin_pass(target: target, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
		// a green rectangle centered in the window
		ctx.set_color(gfx.rgb(0, 255, 0))
		ctx.fill_rect(win_width / 4, 30, win_width / 2, 60)
		text_font.draw_text(ctx, text_msg, win_width / 2 - int(text_width) / 2, text_baseline, size: text_size)
		ctx.end_pass()
		ctx.commit()
		ctx.present(window) or { panic(err.msg()) }
	}

	text_font.free()
	ctx.close_window(window)
	ctx.free()
	return result
}

fn main() {
	clicked :: $run wait_for_click()
	if clicked {
		println('You did it!')
	} else {
		println('Aw. Time is up')
	}
}
