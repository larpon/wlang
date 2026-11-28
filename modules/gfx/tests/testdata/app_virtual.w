// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import gfx
$import os.input

$if !@d.gfx_window {
	$error('app_virtual.w needs `-d gfx_window=virtual`')
} $else $if @d.gfx_window != 'virtual' {
	$error('app_virtual.w needs `-d gfx_window=virtual`')
}

struct VirtualApp {
	window     gfx.Window
	drop_count int
	is_dropped bool
}

fn (a &VirtualApp) init(c &gfx.Context) gfx.AppResult {
	a.window = c.make_window(width: 64, height: 48, title: 'W app') or {
		eprintln(err.msg())
		return .failure
	}
	return .running
}

fn (a &VirtualApp) event(c &gfx.Context, event &input.Event) gfx.AppResult {
	if event.type == .drop_file && event.window == a.window.id {
		a.drop_count++
		assert c.dropped_path(event.num) == '/tmp/w_app_drop.png'
	}
	if event.type == .drop_complete {
		return .success
	}
	return .running
}

fn (a &VirtualApp) frame(c &gfx.Context, frame &gfx.Frame) gfx.AppResult {
	target :: c.window_image(a.window) or { return .failure }
	c.begin_pass(target: target, clear_color: gfx.rgb(10, 20, 30)) or { return .failure }
	c.end_pass()
	c.commit()
	c.present(a.window) or { return .failure }
	if !a.is_dropped {
		c.send_drop(a.window, 4.0, 5.0, ['/tmp/w_app_drop.png']) or { return .failure }
		a.is_dropped = true
	}
	return if frame.index > u64(1) { .failure } else { .running }
}

fn (a &VirtualApp) quit(c &gfx.Context, result gfx.AppResult) {
	c.close_window(a.window)
}

fn main() {
	app := &VirtualApp{}
	result := gfx.run(app)
	assert result == .success
	assert app.drop_count == 1
	println('app virtual ok')
	context.@allocator.free(app)
}
