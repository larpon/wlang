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
