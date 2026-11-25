// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import gfx

$if !@d.gfx_window {
	$error('window_virtual_displays.w needs `-d gfx_window=virtual:1280x720,1600x1200@2,1500x900@1.5`')
} $else $if @d.gfx_window != 'virtual:1280x720,1600x1200@2,1500x900@1.5' {
	$error('window_virtual_displays.w needs `-d gfx_window=virtual:1280x720,1600x1200@2,1500x900@1.5`')
}

fn check_display(gfx_context &gfx.Context, display gfx.Display, name string, bounds gfx.Rect, pixel_width int, pixel_height int, scale f32) {
	info :: gfx_context.display_info(display) or { panic(err.msg()) }
	assert info.name() == name
	assert info.bounds.eq(&bounds), '${name} bounds ${info.bounds}'
	assert info.usable_bounds.eq(&bounds)
	assert info.pixel_width == pixel_width && info.pixel_height == pixel_height
	assert info.scale == scale
	assert info.is_primary == (name == 'VIRTUAL-1')
}

fn main() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	displays :: gfx_context.displays(context.temp_allocator)
	assert displays.len == 3
	assert displays[0].id == gfx_context.primary_display().id
	assert gfx_context.pointer_display().id == displays[0].id
	check_display(gfx_context, displays[0], 'VIRTUAL-1', gfx.Rect{w: 1280, h: 720}, 1280, 720, 1.0)
	check_display(gfx_context, displays[1], 'VIRTUAL-2', gfx.Rect{x: 1280, w: 800, h: 600}, 1600, 1200, 2.0)
	check_display(gfx_context, displays[2], 'VIRTUAL-3', gfx.Rect{x: 2080, w: 1000, h: 600}, 1500, 900, 1.5)
	assert gfx_context.display_at(1279, 0).id == displays[0].id
	assert gfx_context.display_at(1280, 0).id == displays[1].id
	assert gfx_context.display_at(3079, 599).id == displays[2].id
	assert gfx_context.display_at(3080, 0).id == 0

	auto_window := gfx_context.make_window(width: 200, height: 100) or { panic(err.msg()) }
	assert gfx_context.window_x(auto_window) == 0 && gfx_context.window_y(auto_window) == 0
	assert gfx_context.window_display(auto_window).id == displays[0].id
	centered_window := gfx_context.make_window(
		width:   200
		height:  100
		x:       gfx.c_window_pos_centered
		y:       gfx.c_window_pos_centered
		display: displays[1]
	) or { panic(err.msg()) }
	assert gfx_context.window_x(centered_window) == 1280 + ((800 - 200) / 2)
	assert gfx_context.window_y(centered_window) == (600 - 100) / 2
	assert gfx_context.window_display(centered_window).id == displays[1].id
	gfx_context.set_window_pos(centered_window, 2500, 100) or { panic(err.msg()) }
	assert gfx_context.window_display(centered_window).id == displays[2].id
	gfx_context.free()
	println('virtual displays ok')
}
