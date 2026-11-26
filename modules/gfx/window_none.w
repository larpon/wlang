// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import os.input

c_window_none_error :: 'gfx: no window system on this platform'

fn (c &Context) window_shutdown() {}

pub fn (c &Context) make_window(desc WindowDesc) !Window {
	return error(c_window_none_error)
}

pub fn (c &Context) close_window(window Window) {}

pub fn (c &Context) window_image(window Window) !Image {
	return error(c_window_none_error)
}

pub fn (c &Context) window_should_close(window Window) bool {
	return false
}

pub fn (c &Context) present(window Window) ! {
	return error(c_window_none_error)
}

pub fn (c &Context) set_vsync(window Window, is_vsync bool) ! {
	return error(c_window_none_error)
}

pub fn (c &Context) is_vsync(window Window) bool {
	return false
}

pub fn (c &Context) start_window_move(window Window) ! {
	return error(c_window_none_error)
}

pub fn (c &Context) start_window_resize(window Window, edge ResizeEdge) ! {
	return error(c_window_none_error)
}

pub fn (c &Context) set_window_decorated(window Window, is_decorated bool) ! {
	return error(c_window_none_error)
}

pub fn (c &Context) is_window_decorated(window Window) bool {
	return false
}

pub fn (c &Context) set_window_pos(window Window, x int, y int) ! {
	return error(c_window_none_error)
}

pub fn (c &Context) window_x(window Window) int {
	return 0
}

pub fn (c &Context) window_y(window Window) int {
	return 0
}

pub fn (c &Context) window_width(window Window) int {
	return 0
}

pub fn (c &Context) window_height(window Window) int {
	return 0
}

fn (c &Context) display_infos() []DisplayInfo {
	return []DisplayInfo{}
}

pub fn (c &Context) pointer_display() Display {
	return Display{}
}

pub fn (c &Context) window_display(window Window) Display {
	return Display{}
}

pub fn (c &Context) set_window_title(window Window, title string) ! {
	return error(c_window_none_error)
}

pub fn (c &Context) set_window_icon(window Window, icons []WindowIcon) ! {
	return error(c_window_none_error)
}

pub fn (c &Context) set_window_fullscreen(window Window, is_fullscreen bool) ! {
	return error(c_window_none_error)
}

pub fn (c &Context) is_window_fullscreen(window Window) bool {
	return false
}

fn (c &Context) window_events(window Window) !&input.Input {
	return error(c_window_none_error)
}

pub fn (c &Context) poll_event(event &input.Event) bool {
	return false
}
