// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import os.input

libemgamepad :: $system_library 'emscripten'

$c libemgamepad {
	#include "@code.dir/gamepad_emscripten_shim.h"
	$flag .c @code.dir/gamepad_emscripten_shim.c
}

fn w_gfx_em_gamepad_slots() int $foreign libemgamepad
fn w_gfx_em_gamepad_state(index int, axes &f32, buttons &int) int $foreign libemgamepad

c_max_gamepads :: $if @d.gfx_max_gamepads {
	@d.gfx_max_gamepads
} $else {
	8
}
c_em_gamepad_axis_count :: 8 // axes in Linux joystick order: left x, left y, left trigger, right x, right y, right trigger, dpad x, dpad y
c_em_gamepad_button_count :: 31

// EmscriptenGamepad is the state of a gamepad of the browser reported in events.
struct EmscriptenGamepad {
	is_open       bool
	reported_mask int
	reported_axes [c_em_gamepad_axis_count]f32
}

// GamepadState is the gamepad state of a `Context`, polled from the Gamepad API of the browser.
struct GamepadState {
	gamepads []EmscriptenGamepad
}

// open_gamepads opens all connected gamepads of the browser and returns the number of open gamepads.
// NOTE: browsers show a gamepad to the page after one of its buttons is pressed, call it again for those
pub fn (c &Context) open_gamepads() int {
	if c.gamepad_state == nil {
		state := &GamepadState{
			gamepads:   []EmscriptenGamepad{len: c_max_gamepads, @allocator: c.allocator}
			@allocator: c.allocator
		}
		c.gamepad_state = state
	}
	state := &GamepadState(c.gamepad_state)
	slot_count :: w_gfx_em_gamepad_slots()
	axes := [c_em_gamepad_axis_count]f32{}
	buttons := 0
	open_count := 0
	for i := 0; i < state.gamepads.len; i++ {
		if !state.gamepads[i].is_open && i < slot_count && w_gfx_em_gamepad_state(i, &axes[0], &buttons) != 0 {
			state.gamepads[i] = EmscriptenGamepad{
				is_open: true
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
	for gamepad in state.gamepads {
		if gamepad.is_open {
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
	axes := [c_em_gamepad_axis_count]f32{}
	buttons := 0
	for i := 0; i < state.gamepads.len; i++ {
		if !state.gamepads[i].is_open {
			continue
		}
		pad := &state.gamepads[i]
		event.pad = i
		if w_gfx_em_gamepad_state(i, &axes[0], &buttons) == 0 {
			pad.is_open = false
			event.type = .pad_disconnect
			return true
		}
		for button := 0; button < c_em_gamepad_button_count; button++ {
			mask :: 1 << button
			is_down :: (buttons & mask) != 0
			if is_down != ((pad.reported_mask & mask) != 0) {
				pad.reported_mask = pad.reported_mask ^ mask
				event.type = if is_down { .pad_button_down } else { .pad_button_up }
				event.num = button
				return true
			}
		}
		for axis := 0; axis < c_em_gamepad_axis_count; axis++ {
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
