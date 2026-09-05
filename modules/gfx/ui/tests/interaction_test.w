$import gfx.ui
$import os.input

// frame declares a fixed 100x100 tree with a 40x20 'btn' at (30, 40).
fn frame(layout &ui.UI) {
	layout.begin(100, 100)
	layout.open(id: 'root', width: ui.grow(), height: ui.grow(), padding: ui.pad_all(30.0), dir: .top_to_bottom)
	layout.open(width: ui.fixed(40.0), height: ui.fixed(10.0))
	layout.close()
	layout.open(id: 'btn', width: ui.fixed(40.0), height: ui.fixed(20.0))
	layout.close()
	layout.close()
	layout.end() or { panic(err.msg()) }
}

fn test_ui_interaction() {
	layout := ui.new() or { panic(err.msg()) }

	frame(layout)
	r :: layout.element_rect('btn')
	assert int(r.x) == 30 && int(r.y) == 40
	layout.set_pointer(35.0, 45.0, false)
	assert layout.is_hovered('btn')
	assert !layout.is_clicked('btn')
	layout.set_pointer(20.0, 45.0, false)
	assert !layout.is_hovered('btn')

	frame(layout)
	layout.set_pointer(35.0, 45.0, true)
	assert layout.is_clicked('btn')
	frame(layout)
	assert !layout.is_clicked('btn')
	frame(layout)
	layout.set_pointer(35.0, 45.0, false)
	assert !layout.is_clicked('btn')
	frame(layout)
	layout.set_pointer(35.0, 45.0, true)
	assert layout.is_clicked('btn')

	frame(layout)
	layout.feed_event(input.Event{
		type:   .mouse_up
		x:      35.0
		y:      45.0
		button: .mouse_left
	})
	frame(layout)
	layout.feed_event(input.Event{
		type:   .mouse_down
		x:      35.0
		y:      45.0
		button: .mouse_left
	})
	assert layout.is_clicked('btn')

	inp := input.new() or { panic(err.msg()) }
	frame(layout)
	inp.send_mouse_move(35.0, 45.0)
	inp.send_mouse_button(.mouse_left, false)
	layout.apply_input(inp)
	frame(layout)
	assert layout.is_hovered('btn') && !layout.is_clicked('btn')
	inp.send_mouse_button(.mouse_left, true)
	layout.apply_input(inp)
	assert layout.is_clicked('btn')
	inp.free()

	assert layout.top_id() == 'btn'
	layout.set_pointer(5.0, 5.0, false)
	assert layout.top_id() == 'root'
	layout.set_pointer(200.0, 200.0, false)
	assert layout.top_id() == ''

	layout.free()
}
