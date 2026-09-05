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

	ascii := gfx_context.term_string(img, mode: .ascii) or { panic(err.msg()) }
	assert ascii == '@ \n @\n'

	hb := gfx_context.term_string(img, mode: .half_block) or { panic(err.msg()) }
	assert hb == '\e[38;2;255;255;255m\e[48;2;0;0;0m▀\e[38;2;0;0;0m\e[48;2;255;255;255m▀\e[0m\n'

	// white top-left and bottom-right is the quadrant glyph '▚' with a white fg over a black bg
	qd := gfx_context.term_string(img, mode: .quadrant) or { panic(err.msg()) }
	assert qd == '\e[38;2;255;255;255m\e[48;2;0;0;0m▚\e[0m\n'

	gfx_context.free()
}
