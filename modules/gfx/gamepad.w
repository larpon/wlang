// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import os.input

c_max_gamepads :: $if @d.gfx_max_gamepads {
	@d.gfx_max_gamepads
} $else {
	8
}

// js_event mirrors the 8 byte C `struct js_event` of linux/joystick.h.
@[typedef]
struct js_event {
	time   u32 // milliseconds
	value  i16 // axis: -32767..32767, button: 0/1
	type   u8 // 0x01 button, 0x02 axis, `| 0x80` marks a synthetic init event
	number u8 // axis or button number
}

c_js_event_size :: 8
c_js_event_button :: u8(0x01)
c_js_event_axis :: u8(0x02)
c_js_event_init :: u8(0x80)

libc_gamepad :: $system_library 'libc'

$c libc_gamepad {
	#include <fcntl.h>
	#include <unistd.h>
	$flag .ld -lc
}

fn gamepad_open_device(path &char, flags int) int $foreign libc_gamepad 'open'
fn gamepad_read_device(fd int, buf &void, byte_count usize) isize $foreign libc_gamepad 'read'
fn gamepad_close_device(fd int) int $foreign libc_gamepad 'close'
fn gamepad_errno_location() &int $foreign libc_gamepad '__errno_location'

c_gamepad_eintr :: 4
c_gamepad_eagain :: 11

c_gamepad_open_flags :: 2048 // O_RDONLY (0) | O_NONBLOCK on linux

// Gamepad is one gamepad device
struct Gamepad {
	fd      int
	is_open bool
}

// GamepadState is the gamepad state of a `Context`, read via the Linux joystick API without a window.
struct GamepadState {
	gamepads []Gamepad
}

// open_gamepads opens all present `/dev/input/js*` devices non-blocking and returns the number of open gamepads.
// NOTE: Calling it a second time opens hot plugged gamepads.
pub fn (c &Context) open_gamepads() int {
	if c.gamepad_state == nil {
		state := &GamepadState{
			gamepads:   []Gamepad{len: c_max_gamepads, @allocator: c.allocator}
			@allocator: c.allocator
		}
		c.gamepad_state = state
	}
	state := &GamepadState(c.gamepad_state)
	open_count := 0
	for i := 0; i < state.gamepads.len; i++ {
		if state.gamepads[i].is_open {
			open_count++
			continue
		}
		path :: '/dev/input/js${i}'
		fd :: gamepad_open_device(&char(path.str), c_gamepad_open_flags)
		if fd >= 0 {
			state.gamepads[i].fd = fd
			state.gamepads[i].is_open = true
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
	state := &GamepadState(c.gamepad_state)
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
	state := &GamepadState(c.gamepad_state)
	if index < 0 || index >= state.gamepads.len {
		return false
	}
	return state.gamepads[index].is_open
}

// poll_gamepad pops the next pending event of all open gamepads into `event`, or returns `false` if none is pending.
pub fn (c &Context) poll_gamepad(event &input.Event) bool {
	if c.gamepad_state == nil {
		return false
	}
	state := &GamepadState(c.gamepad_state)
	raw_event := js_event{}
	for i := 0; i < state.gamepads.len; i++ {
		if !state.gamepads[i].is_open {
			continue
		}
		read_count :: int(gamepad_read_device(state.gamepads[i].fd, &raw_event, usize(c_js_event_size)))
		if read_count != c_js_event_size {
			is_unplugged := read_count == 0
			if read_count < 0 {
				errno :: *gamepad_errno_location()
				is_unplugged = errno != c_gamepad_eagain && errno != c_gamepad_eintr
			}
			if is_unplugged {
				gamepad_close_device(state.gamepads[i].fd)
				state.gamepads[i].is_open = false
				event.type = .pad_disconnect
				event.pad = i
				return true
			}
			continue
		}
		kind :: raw_event.type & (~c_js_event_init)
		event.pad = i
		event.num = int(raw_event.number)
		if kind == c_js_event_axis {
			event.type = .pad_axis
			event.x = f32(raw_event.value) / 32767.0
			return true
		}
		if kind == c_js_event_button {
			event.type = if raw_event.value != i16(0) {
				.pad_button_down
			} else {
				.pad_button_up
			}
			return true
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
	for i := 0; i < state.gamepads.len; i++ {
		if state.gamepads[i].is_open {
			gamepad_close_device(state.gamepads[i].fd)
			state.gamepads[i].is_open = false
		}
	}
	state.gamepads.free()
	c.allocator.free(state)
	c.gamepad_state = nil
}

fn (c &Context) gamepad_shutdown() {
	c.close_gamepads()
}
