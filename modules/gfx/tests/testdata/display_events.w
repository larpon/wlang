$import gfx
$import os
$import os.input
$import time

fn display_events() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	primary :: gfx_context.primary_display()
	assert primary.id != 0, 'no X server'
	info :: gfx_context.display_info(primary) or { panic(err.msg()) }
	assert info.usable_bounds.x == info.bounds.x && info.usable_bounds.w == info.bounds.w
	workarea :: '${info.bounds.x}, ${info.bounds.y + 30}, ${info.bounds.w}, ${info.bounds.h - 30}'@temp
	res :: os.execute("xprop -root -f _NET_WORKAREA 32c -set _NET_WORKAREA '${workarea}'"@temp, context.temp_allocator)
	assert res.exit_code == 0, res.output
	ev := input.Event{}
	changed_id := 0
	for i := 0; i < 200 && changed_id == 0; i++ {
		for gfx_context.poll_event(&ev) {
			if ev.type == .display_changed {
				changed_id = ev.num
			}
		}
		time.sleep(10 * time.millisecond)
	}
	assert changed_id == int(primary.id)
	changed :: gfx_context.display_info(primary) or { panic(err.msg()) }
	assert changed.usable_bounds.y == info.bounds.y + 30
	assert changed.usable_bounds.h == info.bounds.h - 30
	assert changed.bounds.h == info.bounds.h
	gfx_context.free()
	println('x11 display events ok')
}

$if !@d.gfx_window {
	$error('display_events.w needs `-d gfx_window=x11`')
} $else $if @d.gfx_window != 'x11' {
	$error('display_events.w needs `-d gfx_window=x11`')
}

fn main() {
	display_events()
}
