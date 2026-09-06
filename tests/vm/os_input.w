$import os.input

fn main() {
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
