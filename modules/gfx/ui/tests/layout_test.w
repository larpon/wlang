$import gfx
$import gfx.paint
$import gfx.ui

fn feq(a f32, b f32) bool {
	d := a - b
	if d < 0.0 {
		d = -d
	}
	return d < 0.01
}

fn test_ui_layout() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	layout := ui.new() or { panic(err.msg()) }

	layout.begin(320, 240)
	layout.open(
		id:      'root'
		width:   ui.grow()
		height:  ui.grow()
		dir:     .left_to_right
		gap:     8.0
		padding: ui.pad_all(16.0)
	)
	layout.open(id: 'side', width: ui.fixed(96.0), height: ui.grow())
	layout.close()
	layout.open(id: 'main', width: ui.grow(), height: ui.percent(0.5))
	layout.close()
	layout.close()
	layout.end() or { panic(err.msg()) }

	root :: layout.element_rect('root')
	assert feq(root.w, 320.0) && feq(root.h, 240.0)
	side :: layout.element_rect('side')
	assert feq(side.x, 16.0) && feq(side.y, 16.0)
	assert feq(side.w, 96.0)
	assert feq(side.h, 208.0) // grows across: 240 - 2 * 16
	main_rect :: layout.element_rect('main')
	assert feq(main_rect.x, 120.0) // 16 + 96 + 8
	assert feq(main_rect.w, 184.0) // 320 - 16 - 96 - 8 - 16
	assert feq(main_rect.h, 104.0) // 50% of inner 208

	layout.begin(100, 100)
	layout.open(id: 'r2', width: ui.grow(), height: ui.grow(), align_x: .center)
	layout.open(id: 'box', width: ui.fixed(40.0), height: ui.fixed(20.0))
	layout.close()
	layout.close()
	layout.end() or { panic(err.msg()) }
	box :: layout.element_rect('box')
	assert feq(box.x, 30.0) // (100 - 40) / 2
	assert feq(box.y, 0.0)

	layout.begin(200, 200)
	layout.open(id: 'wrap', dir: .top_to_bottom, gap: 4.0, padding: ui.pad_all(2.0))
	layout.open(width: ui.fixed(30.0), height: ui.fixed(10.0))
	layout.close()
	layout.open(width: ui.fixed(50.0), height: ui.fixed(10.0))
	layout.close()
	layout.close()
	layout.end() or { panic(err.msg()) }
	wrap :: layout.element_rect('wrap')
	assert feq(wrap.w, 54.0) // widest child 50 + 2 * 2
	assert feq(wrap.h, 28.0) // 10 + 4 + 10 + 2 * 2

	img := gfx_context.make_image(width: 8, height: 8) or { panic(err.msg()) }
	layout.begin(8, 8)
	layout.open(width: ui.grow(), height: ui.grow(), color: gfx.rgb(10, 20, 30), padding: ui.pad_all(2.0))
	layout.open(width: ui.grow(), height: ui.grow(), color: gfx.rgb(200, 100, 50))
	layout.close()
	layout.close()
	layout.end() or { panic(err.msg()) }
	device := paint.new_image_device(gfx_context, img, context.@allocator)
	painter := paint.new_painter(device.device())
	painter.begin(clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	layout.draw(painter)
	painter.end()
	painter.free()
	device.free()
	buf := []u8{len: 8 * 8 * 4}
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert int(buf[0]) == 10
	off :: ((4 * 8) + 4) * 4
	assert int(buf[off]) == 200

	layout.begin(10, 10)
	layout.open()
	layout.end() or {
		buf.free()
		layout.free()
		gfx_context.free()
		return
	}
	panic('unbalanced open must fail `end`')
}

fn slider_frame(layout &ui.UI) {
	layout.begin(200, 100)
	layout.open(id: 'root', width: ui.grow(), height: ui.grow(), padding: ui.pad_all(10.0))
	layout.open(id: 'slider', width: ui.fixed(100.0), height: ui.fixed(20.0))
	layout.close()
	layout.close()
	layout.end() or { panic(err.msg()) }
}

fn test_ui_drag() {
	layout := ui.new() or { panic(err.msg()) }
	layout.set_pointer(35.0, 15.0, false)
	slider_frame(layout)
	assert !layout.is_active('slider')
	// press slider
	layout.set_pointer(35.0, 15.0, true)
	slider_frame(layout)
	assert layout.is_active('slider')
	assert feq(layout.pointer_relative_x('slider'), 0.25)
	// drag outside
	layout.set_pointer(500.0, 90.0, true)
	slider_frame(layout)
	assert layout.is_active('slider')
	assert feq(layout.pointer_relative_x('slider'), 1.0)
	assert feq(layout.pointer_relative_y('slider'), 1.0)
	// release
	layout.set_pointer(500.0, 90.0, false)
	slider_frame(layout)
	assert !layout.is_active('slider')
	// press outside does not activate
	layout.set_pointer(150.0, 80.0, true)
	slider_frame(layout)
	assert !layout.is_active('slider')
	layout.free()
}

fn without_colors(row string) string {
	out := []u8{}
	index := 0
	for index < int(row.len) {
		if row[index] == 27 {
			for row[index] != u8(`m`) {
				index++
			}
			index++
			continue
		}
		out << row[index]
		index++
	}
	return out.bytestr()
}

fn test_ui_text() {
	device := paint.new_term_device(20, 6, .half_block, context.@allocator) or { panic(err.msg()) }
	painter := paint.new_painter(device.device())
	layout := ui.new() or { panic(err.msg()) }
	layout.set_painter(painter)
	layout.begin(20, 6)
	layout.open(id: 'root', width: ui.grow(), height: ui.grow(), dir: .left_to_right, gap: 2.0)
	layout.open(id: 'label', text: 'PLAY', color: gfx.rgb(0, 80, 0))
	layout.close()
	layout.open(id: 'button', width: ui.grow(), height: ui.grow(), text: 'OK', align_x: .center, align_y: .center)
	layout.close()
	layout.close()
	layout.end() or { panic(err.msg()) }
	label :: layout.element_rect('label')
	assert feq(label.w, 4.0) && feq(label.h, 2.0)

	painter.begin(clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	layout.draw(painter)
	painter.end()
	rows :: device.string(context.@allocator).split_into_lines()
	// `PLAY` is on the first text row, `OK` is centered in the 14 x 6 button at x 6
	assert rows[0].contains('mP') && rows[0].contains('mY')
	assert rows[1].contains('mO') && rows[1].contains('mK')
	assert without_colors(rows[1]) == '▀▀▀▀▀▀▀▀▀▀▀▀OK▀▀▀▀▀▀'
	layout.free()
	painter.free()
	device.free()
}
