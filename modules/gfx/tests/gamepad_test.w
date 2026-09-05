$import gfx
$import os.input

fn test_gamepad() {
	gfx_context := gfx.new() or { panic(err.msg()) }

	assert gfx_context.gamepad_count() == 0
	assert !gfx_context.is_gamepad_connected(0)
	ev := input.Event{}
	assert !gfx_context.poll_gamepad(&ev)

	gamepad_count :: gfx_context.open_gamepads()
	assert gamepad_count >= 0
	assert gfx_context.gamepad_count() == gamepad_count

	if gamepad_count == 0 {
		assert !gfx_context.poll_gamepad(&ev)
		assert !gfx_context.is_gamepad_connected(0)
	} else {
		drained := 0
		for drained < 256 && gfx_context.poll_gamepad(&ev) {
			assert ev.pad >= 0
			if ev.type == .pad_axis {
				assert ev.x >= -1.0 && ev.x <= 1.0
			}
			drained++
		}
	}

	assert gfx_context.open_gamepads() == gamepad_count
	gfx_context.close_gamepads()
	assert gfx_context.gamepad_count() == 0
	assert !gfx_context.poll_gamepad(&ev)

	gfx_context.free()
}
