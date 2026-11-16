$import gfx
$import gfx.paint

fn paint_scene(painter &paint.Painter) {
	painter.begin(clear_color: gfx.rgb(0, 0, 255)) or { panic(err.msg()) }
	painter.fill_rect(0, 0, 4, 2, paint.Brush{color: gfx.rgb(255, 0, 0)})
	painter.set_pen_color(gfx.rgb(255, 255, 0))
	painter.set_text_size(2.0)
	painter.draw_text(1, 2, 'hé')
	painter.end()
}

fn test_term_device() {
	device := paint.new_term_device(4, 4, .half_block, context.@allocator) or { panic(err.msg()) }
	painter := paint.new_painter(device.device())
	assert painter.width() == 4 && painter.height() == 4
	paint_scene(painter)
	assert painter.text_width('hé', size: 2.0) == 2.0
	rows :: device.string(context.@allocator).split_into_lines()
	assert rows[0].count('\e[38;2;255;0;0m\e[48;2;255;0;0m▀') == 4
	assert rows[1] == '\e[38;2;0;0;255m\e[48;2;0;0;255m▀\e[38;2;255;255;0m\e[48;2;0;0;255mh\e[38;2;255;255;0m\e[48;2;0;0;255mé\e[38;2;0;0;255m\e[48;2;0;0;255m▀\e[0m'
	// shape over text
	painter.begin(load: true) or { panic(err.msg()) }
	painter.fill_rect(1, 3, 1, 1, paint.Brush{color: gfx.rgb(0, 255, 0)})
	painter.end()
	after :: device.string(context.@allocator).split_into_lines()[1]
	assert !after.contains('h') && after.contains('é')

	painter.begin(clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	painter.end()
	assert !device.string(context.@allocator).contains('é')
	painter.free()
	device.free()
}

fn test_term_device_quadrant_and_ascii() {
	quadrant := paint.new_term_device(4, 4, .quadrant, context.@allocator) or { panic(err.msg()) }
	painter := paint.new_painter(quadrant.device())
	paint_scene(painter)

	assert painter.text_width('hé', size: 2.0) == 4.0
	assert quadrant.string(context.@allocator).split_into_lines()[1].contains('mh\e[38;2;255;255;0m\e[48;2;0;0;255mé')
	painter.free()
	ascii := paint.new_term_device(4, 4, .ascii, context.@allocator) or { panic(err.msg()) }
	ascii_painter := paint.new_painter(ascii.device())
	paint_scene(ascii_painter)
	assert ascii.string(context.@allocator).split_into_lines()[3] == ' hé '
	ascii_painter.free()
	quadrant.free()
	ascii.free()
}

fn test_term_device_copy_image() {
	ctx := gfx.new() or { panic(err.msg()) }
	image := ctx.make_image(width: 2, height: 2) or { panic(err.msg()) }
	ctx.begin_pass(target: image, clear_color: gfx.rgb(0, 255, 0)) or { panic(err.msg()) }
	ctx.end_pass()
	device := paint.new_term_device(4, 2, .half_block, context.@allocator) or { panic(err.msg()) }
	device.copy_image(ctx, image) or { panic(err.msg()) }
	row :: device.string(context.@allocator).split_into_lines()[0]
	assert row.starts_with('\e[38;2;0;255;0m\e[48;2;0;255;0m▀\e[38;2;0;255;0m\e[48;2;0;255;0m▀\e[38;2;0;0;0m')
	device.free()
	ctx.free()
}

fn lit_pixels(ctx &gfx.Context, image gfx.Image) int {
	pixels := []u8{len: 32 * 16 * 4}
	ctx.read_pixels(image, pixels) or { panic(err.msg()) }
	lit := 0
	for i := 0; i < pixels.len; i += 4 {
		if pixels[i] > 200 {
			lit++
		}
	}
	pixels.free()
	return lit
}

fn test_image_device_default_font() {
	ctx := gfx.new() or { panic(err.msg()) }
	image := ctx.make_image(width: 32, height: 16) or { panic(err.msg()) }
	device := paint.new_image_device(ctx, image, context.@allocator)
	painter := paint.new_painter(device.device())
	assert painter.width() == 32 && painter.height() == 16

	assert painter.text_width('AB', size: 16.0) == 32.0
	assert painter.text_width('AB', size: 8.0) == 16.0
	painter.begin(clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	painter.set_pen_color(gfx.rgb(255, 255, 255))
	painter.draw_text(0, 0, 'W', size: 16.0)
	painter.end()
	assert lit_pixels(ctx, image) > 20
	painter.free()
	device.free()
	ctx.free()
}

fn test_pen_and_brush() {
	device := paint.new_term_device(8, 8, .ascii, context.@allocator) or { panic(err.msg()) }
	painter := paint.new_painter(device.device())
	painter.begin(clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }

	painter.set_brush_color(gfx.rgb(40, 40, 40))
	painter.set_pen(paint.Pen{color: gfx.rgb(255, 255, 255), width: 2})
	painter.draw_rect(0, 0, 8, 6)

	painter.draw_line(0, 7, 7, 7)
	painter.set_pen(paint.Pen{style: .none})
	painter.draw_line(0, 3, 7, 3)
	painter.draw_text(0, 3, 'x')
	painter.end()
	rows :: device.string(context.@allocator).split_into_lines()
	assert rows[0] == '@@@@@@@@' && rows[1] == '@@@@@@@@'
	assert rows[2] == '@@....@@' && rows[3] == '@@....@@'
	assert rows[4] == '@@@@@@@@' && rows[5] == '@@@@@@@@'
	assert rows[6] == '        ' && rows[7] == '@@@@@@@@'

	painter.begin(clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	painter.set_brush(paint.Brush{style: .none})
	painter.set_pen(paint.Pen{color: gfx.rgb(255, 255, 255), width: 2})
	painter.draw_rect(0, 0, 4, 4)
	painter.end()
	assert device.string(context.@allocator).split_into_lines()[1] == '@@@@    '
	painter.free()
	device.free()
}

fn test_image_device_thick_line() {
	ctx := gfx.new() or { panic(err.msg()) }
	image := ctx.make_image(width: 32, height: 16) or { panic(err.msg()) }
	device := paint.new_image_device(ctx, image, context.@allocator)
	painter := paint.new_painter(device.device())
	painter.begin(clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	painter.set_pen(paint.Pen{color: gfx.rgb(255, 255, 255), width: 4})
	painter.draw_line(2, 8, 30, 8)
	painter.end()

	lit :: lit_pixels(ctx, image)
	assert lit >= 28 * 3 && lit <= 30 * 5
	painter.free()
	device.free()
	ctx.free()
}

fn test_fill_rect_keeps_state() {
	device := paint.new_term_device(4, 2, .ascii, context.@allocator) or { panic(err.msg()) }
	painter := paint.new_painter(device.device())
	painter.set_brush(paint.Brush{style: .none})
	painter.begin(clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }

	painter.fill_rect(0, 0, 2, 2, paint.Brush{color: gfx.rgb(255, 255, 255)})
	painter.set_pen(paint.Pen{style: .none})
	painter.draw_rect(2, 0, 2, 2)
	painter.end()
	assert device.string(context.@allocator).split_into_lines()[0] == '@@  '
	painter.free()
	device.free()
}
