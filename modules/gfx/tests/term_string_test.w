$import gfx

fn test_term_string() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	img := gfx_context.make_image(width: 2, height: 2) or { panic(err.msg()) }
	gfx_context.begin_pass(target: img, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	gfx_context.set_color(gfx.rgb(255, 255, 255))
	gfx_context.draw_point(0, 0)
	gfx_context.draw_point(1, 1)
	gfx_context.end_pass()
	gfx_context.commit()

	ascii :: gfx_context.term_string(img, mode: .ascii) or { panic(err.msg()) }
	assert ascii == '@ \n @\n'

	hb :: gfx_context.term_string(img, mode: .half_block) or { panic(err.msg()) }
	assert hb == '\e[38;2;255;255;255m\e[48;2;0;0;0m▀\e[38;2;0;0;0m\e[48;2;255;255;255m▀\e[0m\n'

	// white top-left and bottom-right is the quadrant glyph '▚' with a white fg over a black bg
	qd :: gfx_context.term_string(img, mode: .quadrant) or { panic(err.msg()) }
	assert qd == '\e[38;2;255;255;255m\e[48;2;0;0;0m▚\e[0m\n'

	gfx_context.free()
}

fn test_term_string_from_pixels_with_cells() {
	// 2 x 4 blue pixels
	pixels := []u8{len: 2 * 4 * 4}
	for i := 0; i < pixels.len; i += 4 {
		pixels[i + 2] = 255
		pixels[i + 3] = 255
	}
	assert gfx.TermMode.half_block.cell_width() == 1 && gfx.TermMode.half_block.cell_height() == 2
	assert gfx.TermMode.quadrant.cell_width() == 2 && gfx.TermMode.ascii.cell_height() == 1
	cells := gfx.make_term_cells(2, 2, context.@allocator)
	cells.set(0, 1, u32(`h`), gfx.rgb(255, 255, 0))
	cells.set(1, 1, u32(`é`), gfx.rgb(255, 255, 0))
	cells.set(5, 5, u32(`x`), gfx.rgb(0, 0, 0)) // outside, ignored
	rows :: gfx.term_string_from_pixels(pixels, 2, 4, &cells).split_into_lines()
	assert rows[0] == '\e[38;2;0;0;255m\e[48;2;0;0;255m▀\e[38;2;0;0;255m\e[48;2;0;0;255m▀\e[0m'
	assert rows[1] == '\e[38;2;255;255;0m\e[48;2;0;0;255mh\e[38;2;255;255;0m\e[48;2;0;0;255mé\e[0m'
	cells.clear_rect(0, 1, 1, 1)
	assert !gfx.term_string_from_pixels(pixels, 2, 4, &cells).contains('h')
	ascii_cells := gfx.make_term_cells(2, 4, context.@allocator)
	ascii_cells.set(1, 3, u32(`A`), gfx.rgb(0, 0, 0))
	assert gfx.term_string_from_pixels(pixels, 2, 4, &ascii_cells, mode: .ascii).split_into_lines()[3].ends_with('A')
	cells.free()
	ascii_cells.free()
	pixels.free()
}
