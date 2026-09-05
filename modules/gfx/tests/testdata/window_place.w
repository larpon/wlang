$import gfx
$import os.input
$import time

fn pump(gfx_context &gfx.Context, ms int) {
	ev := input.Event{}
	for i := 0; i < ms / 10; i++ {
		for gfx_context.poll_event(&ev) {}
		time.sleep(10 * time.millisecond)
	}
}

fn place() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	window := gfx_context.make_window(width: 200, height: 150, x: 140, y: 90, title: 'W place') or {
		println('no X server: skipping')
		gfx_context.free()
		return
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
	gfx_context.free()
	println('x11 window place ok')
}

fn main() {
	// TODO: should be part of `$test {}`
	$if @d.gfx_window {
		$if @d.gfx_window == 'x11' {
			place()
		} $else {
			println('not the x11 window backend: skipping')
		}
	} $else {
		println('not the x11 window backend: skipping')
	}
}
