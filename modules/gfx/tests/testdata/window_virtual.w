// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import gfx
$import os.input

$if !@d.gfx_window {
	$error('window_virtual.w needs `-d gfx_window=virtual`')
} $else $if @d.gfx_window != 'virtual' {
	$error('window_virtual.w needs `-d gfx_window=virtual`')
}

fn main() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	displays :: gfx_context.displays(context.temp_allocator)
	assert displays.len == 1
	primary :: gfx_context.primary_display()
	assert displays[0].id == primary.id
	info :: gfx_context.display_info(primary) or { panic(err.msg()) }
	assert info.bounds.w == 1920 && info.bounds.h == 1080
	assert info.name() == 'VIRTUAL-1'
	assert gfx_context.pointer_display().id == primary.id

	window := gfx_context.make_window(
		width:  128
		height: 96
		x:      gfx.c_window_pos_centered
		y:      gfx.c_window_pos_centered
		title:  'W virtual'
	) or { panic(err.msg()) }
	assert gfx_context.window_x(window) == (1920 - 128) / 2
	assert gfx_context.window_y(window) == (1080 - 96) / 2
	assert gfx_context.window_width(window) == 128
	assert gfx_context.window_height(window) == 96
	assert gfx_context.window_display(window).id == primary.id
	gfx_context.set_window_pos(window, 10, 20) or { panic(err.msg()) }
	assert gfx_context.window_x(window) == 10
	assert gfx_context.window_y(window) == 20
	gfx_context.set_window_decorated(window, false) or { panic(err.msg()) }
	assert !gfx_context.is_window_decorated(window)
	gfx_context.set_vsync(window, false) or { panic(err.msg()) }
	assert !gfx_context.is_vsync(window)

	target :: gfx_context.window_image(window) or { panic(err.msg()) }
	gfx_context.begin_pass(target: target, clear_color: gfx.rgb(30, 40, 80)) or { panic(err.msg()) }
	gfx_context.set_color(gfx.rgb(255, 220, 0))
	gfx_context.fill_rect(10, 10, 108, 76)
	gfx_context.end_pass()
	gfx_context.commit()
	gfx_context.present(window) or { panic(err.msg()) }
	pixels := []u8{len: 128 * 96 * 4, @allocator: context.temp_allocator}
	gfx_context.read_pixels(target, pixels) or { panic(err.msg()) }
	assert pixels[0] == 30 && pixels[1] == 40 && pixels[2] == 80
	center :: ((48 * 128) + 64) * 4
	assert pixels[center] == 255 && pixels[center + 1] == 220 && pixels[center + 2] == 0

	event := input.Event{}
	assert !gfx_context.poll_event(&event)

	// title and icons
	gfx_context.set_window_title(window, 'W virtual 2') or { panic(err.msg()) }
	icon_pixels := []u8{len: 8 * 4 * 4, @allocator: context.temp_allocator}
	gfx_context.set_window_icon(window, [gfx.WindowIcon{width: 8, height: 4, pixels: icon_pixels}]) or {
		panic(err.msg())
	}
	gfx_context.set_window_icon(window, []gfx.WindowIcon{}) or { panic(err.msg()) }
	gfx_context.set_window_icon(window, [gfx.WindowIcon{width: 9, height: 4, pixels: icon_pixels}]) or {
		assert err.msg().contains('needs 144 bytes')
	}

	// Test window drop events
	gfx_context.send_drop(window, 5.0, 6.0, ['/tmp/a.txt', '/tmp/b c.png']) or { panic(err.msg()) }
	assert gfx_context.poll_event(&event) && event.type == .drop_file && event.window == window.id
	assert event.x == 5.0 && event.y == 6.0
	first_id :: event.num
	assert gfx_context.poll_event(&event) && event.type == .drop_file
	second_id :: event.num
	assert gfx_context.poll_event(&event) && event.type == .drop_complete && event.num == 2
	assert !gfx_context.poll_event(&event)
	assert gfx_context.dropped_path(first_id) == '/tmp/a.txt'
	assert gfx_context.dropped_path(second_id) == '/tmp/b c.png'
	gfx_context.send_drop(window, 1.0, 1.0, ['/tmp/d']) or { panic(err.msg()) }
	assert gfx_context.poll_event(&event) && event.type == .drop_file
	assert gfx_context.dropped_path(first_id) == ''
	assert gfx_context.dropped_path(event.num) == '/tmp/d'
	assert gfx_context.poll_event(&event) && event.type == .drop_complete && event.num == 1
	many_paths := []string{len: 300, init: '/tmp/many', @allocator: context.temp_allocator}
	gfx_context.send_drop(window, 0.0, 0.0, many_paths) or { panic(err.msg()) }
	drop_count := 0
	for gfx_context.poll_event(&event) {
		if event.type == .drop_file {
			assert gfx_context.dropped_path(event.num) == '/tmp/many'
			drop_count++
		}
	}
	assert drop_count == 300

	// Test fullscreen
	gfx_context.set_window_fullscreen(window, true) or { panic(err.msg()) }
	assert gfx_context.is_window_fullscreen(window)
	assert gfx_context.window_width(window) == 1920 && gfx_context.window_height(window) == 1080
	assert gfx_context.poll_event(&event) && event.type == .resize && event.x == 1920.0 && event.y == 1080.0
	gfx_context.set_window_fullscreen(window, false) or { panic(err.msg()) }
	assert !gfx_context.is_window_fullscreen(window)
	assert gfx_context.window_width(window) == 128 && gfx_context.window_x(window) == 10
	assert gfx_context.poll_event(&event) && event.type == .resize && event.x == 128.0
	assert !gfx_context.poll_event(&event)
	assert !gfx_context.window_should_close(window)
	gfx_context.close_window(window)
	assert gfx_context.window_should_close(window)
	gfx_context.window_image(window) or {
		assert err.msg().contains('stale')
	}
	gfx_context.present(window) or {
		assert err.msg().contains('stale')
	}
	gfx_context.free()
	println('virtual window ok')
}
