// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Opens a window with a generated icon and prints paths of files dropped on to the window.
//   wlang run examples/gfx/drop_files.w
//
// Drag files from a file manager onto the window, `f` toggles fullscreen, `esc` quits.

$import gfx
$import os.input
$import time

fn make_icon(size int) gfx.WindowIcon {
	pixels := []u8{len: size * size * 4}
	center :: f32(size) / 2.0
	for y := 0; y < size; y++ {
		for x := 0; x < size; x++ {
			dx :: f32(x) + 0.5 - center
			dy :: f32(y) + 0.5 - center
			offset :: ((y * size) + x) * 4
			pixels[offset] = u8((x * 255) / size)
			pixels[offset + 1] = u8((y * 255) / size)
			pixels[offset + 2] = 200
			pixels[offset + 3] = if (dx * dx) + (dy * dy) <= center * center { 255 } else { 0 }
		}
	}
	return gfx.WindowIcon{
		width:  size
		height: size
		pixels: pixels
	}
}

fn main() {
	ctx := gfx.new() or { panic(err.msg()) }
	icons := [make_icon(16), make_icon(32), make_icon(64)]
	window := ctx.make_window(width: 320, height: 200, title: 'Drop files here', icons: icons) or {
		println('no window system: skipping (${err.msg()})')
		ctx.free()
		return
	}
	for icon in icons {
		icon.pixels.free()
	}
	icons.free()
	target := ctx.window_image(window) or { panic(err.msg()) }
	event := input.Event{}
	run_time := time.new_stopwatch()
	is_dragging := false
	drop_count := 0
	for !ctx.window_should_close(window) {
		$if @d.auto_quit {
			if run_time.elapsed().seconds() >= f64(@d.auto_quit) {
				break
			}
		}
		for ctx.poll_event(&event) {
			if event.type == .window_close || (event.type == .key_down && event.key == .key_esc) {
				ctx.close_window(window)
			}
			if event.type == .key_down && event.key == .key_f && !event.is_repeat {
				ctx.set_window_fullscreen(window, !ctx.is_window_fullscreen(window)) or { println(err.msg()) }
			}
			if event.type == .resize {
				println('resized to ${int(event.x)}x${int(event.y)}'@temp)
			}
			if event.type == .drag_enter || event.type == .drag_move {
				is_dragging = true
			}
			if event.type == .drag_leave {
				is_dragging = false
			}
			if event.type == .drop_file {
				println('dropped at (${event.x}, ${event.y}): ${ctx.dropped_path(event.num)}'@temp)
			}
			if event.type == .drop_complete {
				is_dragging = false
				drop_count += event.num
				ctx.set_window_title(window, '${drop_count} files dropped'@temp) or { println(err.msg()) }
			}
		}
		if ctx.window_should_close(window) {
			break
		}
		background :: if is_dragging { gfx.rgb(40, 90, 60) } else { gfx.rgb(30, 30, 50) }
		ctx.begin_pass(target: target, clear_color: background) or { panic(err.msg()) }
		ctx.set_color(gfx.rgb(200, 200, 220))
		ctx.draw_rect(8, 8, ctx.window_width(window) - 16, ctx.window_height(window) - 16)
		ctx.end_pass()
		ctx.commit()
		ctx.present(window) or { panic(err.msg()) }
	}
	ctx.close_window(window)
	ctx.free()
}
