// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import os.input

fn (c &Context) gamepad_shutdown() {}

pub fn (c &Context) open_gamepads() int {
	return 0
}

pub fn (c &Context) gamepad_count() int {
	return 0
}

pub fn (c &Context) is_gamepad_connected(index int) bool {
	return false
}

pub fn (c &Context) poll_gamepad(event &input.Event) bool {
	return false
}

pub fn (c &Context) close_gamepads() {}
