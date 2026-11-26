// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import gfx
$import os
$import os.input
$import time

c_title :: 'W props ü'

fn pump(ctx &gfx.Context, window gfx.Window, ms int, events &[]input.Event) {
	event := input.Event{}
	stopwatch := time.new_stopwatch()
	for stopwatch.elapsed().milliseconds() < ms {
		for ctx.poll_event(&event) {
			events << event
		}
		target :: ctx.window_image(window) or { panic(err.msg()) }
		ctx.begin_pass(target: target, clear_color: gfx.rgb(10, 80, 10)) or { panic(err.msg()) }
		ctx.end_pass()
		ctx.present(window) or { panic(err.msg()) }
	}
}

fn main() {
	a := context.temp_allocator
	ctx := gfx.new() or { panic(err.msg()) }
	pixels := []u8{len: 16 * 16 * 4, init: 255, @allocator: a}
	window := ctx.make_window(width: 200, height: 150, x: 0, y: 0, title: 'W props') or { panic(err.msg()) }
	ctx.set_window_title(window, c_title) or { panic(err.msg()) }
	ctx.set_window_icon(window, [gfx.WindowIcon{width: 16, height: 16, pixels: pixels}, gfx.WindowIcon{width: 2, height: 1, pixels: pixels}]) or {
		panic(err.msg())
	}
	events := []input.Event{@allocator: a}
	pump(ctx, window, 200, &events)
	props :: os.execute('xprop -name "${c_title}" _NET_WM_NAME WM_NAME XdndAware _NET_WM_ICON'@(a), a)
	// xprop escapes the UTF-8 bytes in a C locale
	assert props.output.contains('_NET_WM_NAME(UTF8_STRING) = "${c_title}"'@(a)) || props.output.contains('_NET_WM_NAME(UTF8_STRING) = "W props \\303\\274"'), props.output
	assert props.output.contains('XdndAware(ATOM) = BITMAP'), props.output // atom 5, XDND version 5
	// xprop draws the icons
	assert props.output.contains('Icon (16 x 16):') && props.output.contains('Icon (2 x 1):'), props.output

	// Xvfb has no window manager, the window covers the display itself
	ctx.set_window_fullscreen(window, true) or { panic(err.msg()) }
	events.clear()
	pump(ctx, window, 300, &events)
	assert ctx.is_window_fullscreen(window)
	assert ctx.window_width(window) == 1280 && ctx.window_height(window) == 800
	assert events.len > 0 && events[events.len - 1].type == .resize && events[events.len - 1].x == 1280.0, events.str()
	ctx.set_window_fullscreen(window, false) or { panic(err.msg()) }
	events.clear()
	pump(ctx, window, 300, &events)
	assert !ctx.is_window_fullscreen(window)
	assert ctx.window_width(window) == 200 && ctx.window_height(window) == 150

	// key repeats as presses with `is_repeat`
	os.execute('xdotool mousemove 50 50 keydown a sleep 0.8 keyup a', a)
	events.clear()
	pump(ctx, window, 200, &events)
	key_events := []input.Event{@allocator: a}
	for event in events {
		if event.key == .key_a {
			key_events << event
		}
	}
	assert key_events.len >= 3, key_events.str()
	assert key_events[0].type == .key_down && !key_events[0].is_repeat, key_events.str()
	for i := 1; i < key_events.len - 1; i++ {
		assert key_events[i].type == .key_down && key_events[i].is_repeat, key_events.str()
	}
	assert key_events[key_events.len - 1].type == .key_up, key_events.str()
	ctx.free()
	println('x11 window props ok')
}
