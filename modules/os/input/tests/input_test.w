$import os.input

fn test_input() {
	inp := input.new(event_queue_size: 4) or { panic(err.msg()) }

	inp.send_key(.key_a, true)
	inp.send_mouse_move(10.0, 20.0)
	assert inp.pending() == 2
	assert inp.key_down(.key_a)
	assert inp.key_pressed(.key_a)
	assert inp.pointer_x() == 10.0 && inp.pointer_y() == 20.0
	ev := input.Event{}
	assert inp.poll(&ev) && ev.type == .key_down && ev.key == .key_a
	assert inp.poll(&ev) && ev.type == .mouse_move && ev.x == 10.0
	assert !inp.poll(&ev)

	inp.new_frame()
	inp.send_key(.key_a, true) // repeat while held
	assert inp.key_down(.key_a)
	assert !inp.key_pressed(.key_a)
	inp.send_key(.key_a, false)
	assert !inp.key_down(.key_a)
	assert inp.key_released(.key_a)
	inp.clear()

	inp.send_mouse_move(1.0, 1.0)
	inp.send_mouse_move(2.0, 2.0)
	inp.send_mouse_move(3.0, 3.0)
	assert inp.pending() == 1
	inp.send_mouse_button(.mouse_left, true)
	inp.send_mouse_move(4.0, 4.0)
	assert inp.pending() == 3
	assert inp.poll(&ev) && ev.type == .mouse_move && ev.x == 3.0
	assert inp.poll(&ev) && ev.type == .mouse_down && ev.button == .mouse_left
	assert inp.button_down(.mouse_left)
	assert inp.button_pressed(.mouse_left)
	assert inp.poll(&ev) && ev.x == 4.0
	inp.send_mouse_button(.mouse_left, false)
	assert !inp.button_down(.mouse_left)
	assert inp.button_released(.mouse_left)
	inp.clear()

	inp.send_scroll(0.0, 1.0)
	inp.send_scroll(0.0, 2.0)
	assert inp.wheel_y() == 3.0
	inp.new_frame()
	assert inp.wheel_y() == 0.0
	inp.clear()

	inp.send_key(.key_1, true)
	inp.send_key(.key_2, true)
	inp.send_key(.key_3, true)
	inp.send_key(.key_4, true)
	inp.send_key(.key_5, true) // dropped queue size is 4
	assert inp.pending() == 4
	assert inp.key_down(.key_5)
	inp.clear()

	assert input.key_from_code(30) == .key_a
	assert input.key_from_code(1) == .key_esc
	assert input.key_from_code(999) == .key_none

	assert input.key_to_keycode(.key_a, false) == int(`a`)
	assert input.key_to_keycode(.key_a, true) == int(`A`)
	assert input.key_to_keycode(.key_1, true) == int(`!`)
	assert input.key_to_keycode(.key_esc, false) == 27
	assert input.key_to_keycode(.key_f1, false) == (input.c_keycode_mask | int(input.Key.key_f1))

	inp.send_key(.key_leftshift, true)
	assert inp.shift_down()
	inp.send_key(.key_b, true)
	inp.clear()
	inp.send_key(.key_b, true) // repeat still shifted
	assert inp.poll(&ev) && ev.key == .key_b && ev.keycode == int(`B`)
	inp.send_key(.key_leftshift, false)
	inp.send_key(.key_b, false)
	inp.send_key(.key_b, true)
	inp.clear()
	inp.send_key(.key_b, true)
	assert inp.poll(&ev) && ev.keycode == int(`b`)
	assert !inp.shift_down()
	inp.clear()

	inp.push(input.Event{
		type:   .mouse_down
		window: 7
		button: .mouse_left
	})
	inp.push(input.Event{
		type:   .mouse_down
		window: 9
		button: .mouse_middle
	})
	inp.push(input.Event{
		type:   .key_down
		window: 7
		key:    .key_b
	})
	inp.drop_window(7)
	assert inp.pending() == 1
	assert inp.poll(&ev) && ev.window == 9 && ev.button == .mouse_middle

	inp.free()

	println('ok')
}

fn test_make() {
	inp := input.make(event_queue_size: 4) or { panic(err.msg()) }
	inp.send_key(.key_a, true)
	assert inp.key_down(.key_a)
	assert inp.key_pressed(.key_a)
	assert inp.pending() == 1
	ev := input.Event{}
	assert inp.poll(&ev) && ev.key == .key_a
	inp.new_frame()
	assert inp.key_down(.key_a)
	assert !inp.key_pressed(.key_a)
	inp.free()
}

fn test_key_from_usb_hid() {
	assert input.key_from_usb_hid(4) == .key_a
	assert input.key_from_usb_hid(5) == .key_b
	assert input.key_from_usb_hid(29) == .key_z
	assert input.key_from_usb_hid(30) == .key_1
	assert input.key_from_usb_hid(39) == .key_0
	assert input.key_from_usb_hid(40) == .key_enter
	assert input.key_from_usb_hid(41) == .key_esc
	assert input.key_from_usb_hid(44) == .key_space
	assert input.key_from_usb_hid(58) == .key_f1
	assert input.key_from_usb_hid(69) == .key_f12
	assert input.key_from_usb_hid(79) == .key_right
	assert input.key_from_usb_hid(80) == .key_left
	assert input.key_from_usb_hid(81) == .key_down
	assert input.key_from_usb_hid(82) == .key_up
	assert input.key_from_usb_hid(89) == .key_kp1
	assert input.key_from_usb_hid(98) == .key_kp0
	assert input.key_from_usb_hid(103) == .key_kpequal
	assert input.key_from_usb_hid(104) == .key_f13
	assert input.key_from_usb_hid(115) == .key_f24
	assert input.key_from_usb_hid(127) == .key_mute
	assert input.key_from_usb_hid(224) == .key_leftctrl
	assert input.key_from_usb_hid(225) == .key_leftshift
	assert input.key_from_usb_hid(226) == .key_leftalt
	assert input.key_from_usb_hid(229) == .key_rightshift
	// Unassigned usage ids, and anything outside the page, are no key at all.
	assert input.key_from_usb_hid(0) == .key_none
	assert input.key_from_usb_hid(3) == .key_none
	assert input.key_from_usb_hid(-1) == .key_none
	assert input.key_from_usb_hid(4096) == .key_none
}

fn test_reserve_queued_events() {
	inp := input.new(event_queue_size: 2) or { panic(err.msg()) }
	inp.send_key(.key_1, true)
	inp.send_key(.key_2, true)
	ev := input.Event{}
	assert inp.poll(&ev) && ev.key == .key_1
	inp.send_key(.key_3, true) // wraps around the ring
	inp.reserve(3)
	inp.send_key(.key_4, true)
	inp.send_key(.key_5, true)
	inp.send_key(.key_6, true)
	assert inp.pending() == 5
	expected :: [input.Key.key_2, .key_3, .key_4, .key_5, .key_6]
	for key in expected {
		assert inp.poll(&ev) && ev.key == key
	}
	assert !inp.poll(&ev)
	inp.free()
}

fn test_repeat_is_no_new_press() {
	inp := input.new() or { panic(err.msg()) }
	inp.push(input.Event{
		type:      .key_down
		key:       .key_a
		is_repeat: true
	})
	assert inp.key_down(.key_a)
	assert !inp.key_pressed(.key_a)
	ev := input.Event{}
	assert inp.poll(&ev) && ev.is_repeat
	inp.free()
}

fn test_key_from_android_keycode() {
	assert input.key_from_android_keycode(29) == .key_a
	assert input.key_from_android_keycode(7) == .key_0
	assert input.key_from_android_keycode(66) == .key_enter
	assert input.key_from_android_keycode(67) == .key_backspace
	assert input.key_from_android_keycode(111) == .key_esc
	// AKEYCODE_BACK is the evdev KEY_BACK
	assert input.key_from_android_keycode(4) == .key_back
	assert int(input.Key.key_back) == 158
	assert input.key_from_android_keycode(0) == .key_none
}

fn test_key_from_dom_code() {
	assert input.key_from_dom_code('KeyA') == .key_a
	assert input.key_from_dom_code('KeyZ') == .key_z
	assert input.key_from_dom_code('Digit0') == .key_0
	assert input.key_from_dom_code('Escape') == .key_esc
	assert input.key_from_dom_code('Space') == .key_space
	assert input.key_from_dom_code('ArrowLeft') == .key_left
	assert input.key_from_dom_code('ArrowUp') == .key_up
	assert input.key_from_dom_code('Numpad5') == .key_kp5
	assert input.key_from_dom_code('NumpadEnter') == .key_kpenter
	assert input.key_from_dom_code('ShiftLeft') == .key_leftshift
	assert input.key_from_dom_code('MetaRight') == .key_rightmeta
	assert input.key_from_dom_code('F12') == .key_f12
	assert input.key_from_dom_code('F24') == .key_f24
	assert input.key_from_dom_code('IntlBackslash') == .key_102nd
	assert input.key_from_dom_code('') == .key_none
	assert input.key_from_dom_code('NoSuchKey') == .key_none
}
