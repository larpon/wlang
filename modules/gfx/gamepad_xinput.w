// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import os.input

xinput1_4 :: $system_library 'xinput1_4'

$c xinput1_4 {
	#include <windows.h>
	#include <xinput.h>
	$flag .ld -lxinput1_4
}

@[foreign: xinput1_4; typedef; size: 12]
struct XINPUT_GAMEPAD {
	wButtons      u16
	bLeftTrigger  u8
	bRightTrigger u8
	sThumbLX      i16
	sThumbLY      i16
	sThumbRX      i16
	sThumbRY      i16
}

@[foreign: xinput1_4; typedef; size: 16]
struct XINPUT_STATE {
	dwPacketNumber u32
	Gamepad        XINPUT_GAMEPAD
}

fn XInputGetState(user_index u32, state &XINPUT_STATE) u32 $foreign xinput1_4

c_xinput_max_gamepads :: 4 // XInput user slots
c_xinput_axis_count :: 8 // axes in Linux joystick order: left x, left y, left trigger, right x, right y, right trigger, dpad x, dpad y

// XInput button masks in the button order of the Linux joystick API (`xpad`): A, B, X, Y, left and right
// shoulder, back, start, guide, left and right thumb
c_xinput_button_masks :: [11]u16{0x1000, 0x2000, 0x4000, 0x8000, 0x0100, 0x0200, 0x0020, 0x0010, 0x0400, 0x0040, 0x0080}

struct XInputPad {
	is_open       bool
	reported_axes [c_xinput_axis_count]f32
	reported_mask u16
}

struct GamepadState {
	gamepads []XInputPad
}

// open_gamepads opens the connected XInput gamepads and returns the number of open gamepads.
// NOTE: Calling it a second time opens hot plugged gamepads.
pub fn (c &Context) open_gamepads() int {
	if c.gamepad_state == nil {
		c.gamepad_state = &GamepadState{
			gamepads:   []XInputPad{len: c_xinput_max_gamepads, @allocator: c.allocator}
			@allocator: c.allocator
		}
	}
	state := &GamepadState(c.gamepad_state)
	open_count := 0
	for i := 0; i < state.gamepads.len; i++ {
		if !state.gamepads[i].is_open {
			xinput_state := XINPUT_STATE{}
			if XInputGetState(u32(i), &xinput_state) == u32(0) {
				state.gamepads[i] = XInputPad{
					is_open: true
				}

				// trigger at -1.0 like the Linux joystick API
				state.gamepads[i].reported_axes[2] = -1.0
				state.gamepads[i].reported_axes[5] = -1.0
			}
		}
		if state.gamepads[i].is_open {
			open_count++
		}
	}
	return open_count
}

// gamepad_count returns the number of currently open gamepads.
pub fn (c &Context) gamepad_count() int {
	if c.gamepad_state == nil {
		return 0
	}
	state :: &GamepadState(c.gamepad_state)
	open_count := 0
	for i := 0; i < state.gamepads.len; i++ {
		if state.gamepads[i].is_open {
			open_count++
		}
	}
	return open_count
}

// is_gamepad_connected returns `true` if gamepad `index` is open.
pub fn (c &Context) is_gamepad_connected(index int) bool {
	if c.gamepad_state == nil {
		return false
	}
	state :: &GamepadState(c.gamepad_state)
	if index < 0 || index >= state.gamepads.len {
		return false
	}
	return state.gamepads[index].is_open
}

// poll_gamepad pops the next change of all open gamepads into `event`, or returns `false` if none is pending.
// Buttons and axes are numbered like the Linux joystick API numbers an Xbox gamepad.
pub fn (c &Context) poll_gamepad(event &input.Event) bool {
	if c.gamepad_state == nil {
		return false
	}
	state := &GamepadState(c.gamepad_state)
	for i := 0; i < state.gamepads.len; i++ {
		if !state.gamepads[i].is_open {
			continue
		}
		pad := &state.gamepads[i]
		xinput_state := XINPUT_STATE{}
		if XInputGetState(u32(i), &xinput_state) != u32(0) {
			pad.is_open = false
			event.type = .pad_disconnect
			event.pad = i
			return true
		}
		event.pad = i
		buttons :: xinput_state.Gamepad.wButtons
		for button, mask in c_xinput_button_masks {
			is_down :: (buttons & mask) != u16(0)
			if is_down != ((pad.reported_mask & mask) != u16(0)) {
				pad.reported_mask = pad.reported_mask ^ mask
				event.type = if is_down { .pad_button_down } else { .pad_button_up }
				event.num = button
				return true
			}
		}
		axes :: xinput_axes(xinput_state.Gamepad)
		for axis := 0; axis < c_xinput_axis_count; axis++ {
			if axes[axis] != pad.reported_axes[axis] {
				pad.reported_axes[axis] = axes[axis]
				event.type = .pad_axis
				event.num = axis
				event.x = axes[axis]
				return true
			}
		}
	}
	return false
}

// xinput_axes returns the axes of `gamepad` from -1.0 to 1.0 in Linux joystick order, down and right positive.
fn xinput_axes(gamepad XINPUT_GAMEPAD) [c_xinput_axis_count]f32 {
	axes := [c_xinput_axis_count]f32{}
	axes[0] = xinput_thumb(gamepad.sThumbLX)
	axes[1] = -xinput_thumb(gamepad.sThumbLY)
	axes[2] = (f32(gamepad.bLeftTrigger) / 127.5) - 1.0
	axes[3] = xinput_thumb(gamepad.sThumbRX)
	axes[4] = -xinput_thumb(gamepad.sThumbRY)
	axes[5] = (f32(gamepad.bRightTrigger) / 127.5) - 1.0
	// dpad masks are up 0x1, down 0x2, left 0x4 and right 0x8
	buttons :: gamepad.wButtons
	axes[6] = xinput_dpad_axis(buttons, u16(0x4), u16(0x8))
	axes[7] = xinput_dpad_axis(buttons, u16(0x1), u16(0x2))
	return axes
}

// xinput_dpad_axis returns `-1.0` if the button of `negative_mask` is down, `1.0` for `positive_mask`, or `0.0`.
fn xinput_dpad_axis(buttons u16, negative_mask u16, positive_mask u16) f32 {
	if (buttons & negative_mask) != u16(0) {
		return -1.0
	}
	if (buttons & positive_mask) != u16(0) {
		return 1.0
	}
	return 0.0
}

fn xinput_thumb(value i16) f32 {
	return if value < i16(-32767) { -1.0 } else { f32(value) / 32767.0 }
}

// close_gamepads closes *all* open gamepads and release their state.
pub fn (c &Context) close_gamepads() {
	if c.gamepad_state == nil {
		return
	}
	state := &GamepadState(c.gamepad_state)
	state.gamepads.free()
	c.allocator.free(state)
	c.gamepad_state = nil
}

fn (c &Context) gamepad_shutdown() {
	c.close_gamepads()
}
