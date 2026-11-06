$import gfx
$import os.input
$import time

$if !@d.gfx_window {
	$error('window_place.w needs `-d gfx_window=x11`')
} $else $if @d.gfx_window != 'x11' {
	$error('window_place.w needs `-d gfx_window=x11`')
}

fn main() {
	place()
}

fn pump(gfx_context &gfx.Context, ms int) {
	ev := input.Event{}
	for i := 0; i < ms / 10; i++ {
		for gfx_context.poll_event(&ev) {}
		time.sleep(10 * time.millisecond)
	}
}

fn place_on_display(gfx_context &gfx.Context) {
	displays :: gfx_context.displays(context.temp_allocator)
	assert displays.len > 0
	primary :: gfx_context.primary_display()
	assert primary.id != 0
	assert displays[0].id == primary.id
	info :: gfx_context.display_info(primary) or { panic(err.msg()) }
	assert info.display.id == primary.id
	assert info.bounds.w > 0 && info.bounds.h > 0
	assert info.pixel_width == info.bounds.w
	assert info.scale == 1.0
	assert info.name().len > 0
	assert gfx_context.display_at(info.bounds.x, info.bounds.y).id == primary.id
	assert gfx_context.display_at(-100000, -100000).id == 0
	gfx_context.display_info(gfx.Display{}) or {
		assert err.msg().contains('no display')
	}
	window := gfx_context.make_window(
		width:   120
		height:  80
		x:       gfx.c_window_pos_centered
		y:       gfx.c_window_pos_centered
		display: primary
		title:   'W centered'
	) or { panic(err.msg()) }
	pump(gfx_context, 300)
	usable :: info.usable_bounds
	assert gfx_context.window_x(window) == usable.x + ((usable.w - 120) / 2)
	assert gfx_context.window_y(window) == usable.y + ((usable.h - 80) / 2)
	assert gfx_context.window_display(window).id == primary.id
	gfx_context.close_window(window)
}

fn place() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	window := gfx_context.make_window(width: 200, height: 150, x: 140, y: 90, title: 'W place') or {
		panic(err.msg())
	}
	pump(gfx_context, 300)
	assert gfx_context.window_x(window) == 140
	assert gfx_context.window_y(window) == 90
	assert gfx_context.window_width(window) == 200
	assert gfx_context.window_height(window) == 150
	gfx_context.set_window_pos(window, 420, 260) or { panic(err.msg()) }
	pump(gfx_context, 300)
	assert gfx_context.window_x(window) == 420
	assert gfx_context.window_y(window) == 260
	gfx_context.close_window(window)
	place_on_display(gfx_context)
	gfx_context.free()
	println('x11 window place ok')
}
