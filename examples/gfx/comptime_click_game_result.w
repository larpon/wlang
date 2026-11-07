// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Opens a window at *compile time* and waits up to ~3 seconds for a mouse click inside.
// If clicked in time, the compile-time constant `clicked` become `true`. Runtime code then echo the result.
// Compile `w` with `-d code_what_time` to see that code actually run at compile time
$import gfx
$import gfx.font.mini
$import os.input
$import time

c_win_width :: 480
c_win_height :: 120
c_message :: 'Click here in time to win!'

c_deadline :: $if @d.deadline { @d.deadline } $else { 3.0 }

// wait_for_click opens a small window and polls for a mouse button press for up to `c_deadline` seconds. Returns `true` if clicked in time.
fn wait_for_click() bool {
	ctx := gfx.new() or { panic(err.msg()) }
	window := ctx.make_window(width: c_win_width, height: c_win_height, title: 'Compile Time Execution Example') or {
		println('no window system: skipping (${err.msg()})')
		ctx.free()
		return false
	}
	target := ctx.window_image(window) or { panic(err.msg()) }

	message_x := (c_win_width - mini.text_width(c_message, 1)) / 2
	result := false
	event := input.Event{}
	run_time := time.new_stopwatch()
	for run_time.elapsed().seconds() < f64(c_deadline) && !ctx.window_should_close(window) {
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
		ctx.fill_rect(c_win_width / 4, 30, c_win_width / 2, 60)
		mini.draw_text(ctx, c_message, message_x, 100)
		ctx.end_pass()
		ctx.commit()
		ctx.present(window) or { panic(err.msg()) }
	}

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
