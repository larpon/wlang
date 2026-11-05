// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// An immediate mode dashboard with `gfx.ui`, driven by `os.input` events.
// Terminal mode plays a scripted hover and click with synthetic mouse events:
//   cmd/wlang run examples/gfx/ui_demo.w
// Window mode takes real mouse input, the wheel resizes the card and ESC quits:
//   cmd/wlang -b c run examples/gfx/ui_demo.w --windowed

$import gfx
$import gfx.ui
$import os.input
$import time

c_terminal_width :: 96
c_terminal_height :: 64
c_window_scale :: 4
c_button_id :: 'button'

// App carries the context, the render target, the layout engine and the state the button changes.
struct App {
	ctx                  &gfx.Context
	target               gfx.Image
	ui_layout            &ui.UI
	input_state          &input.Input
	element_scale        f32 = 1.0
	card_height_fraction f32 = 0.4
	button_clicks        int
}

fn new_app() !&App {
	ctx := gfx.new()!
	return &App{
		ctx:         ctx
		target:      ctx.make_image(width: c_terminal_width, height: c_terminal_height)!
		ui_layout:   ui.new()!
		input_state: input.new()!
	}
}

fn (a &App) free() {
	a.input_state.free()
	a.ui_layout.free()
	a.ctx.free()
}

fn (a &App) frame() ! {
	layout :: a.ui_layout
	scale :: a.element_scale
	if layout.is_clicked(c_button_id) {
		a.button_clicks++
	}
	button_color := gfx.rgb(70, 110, 220)
	if layout.is_hovered(c_button_id) {
		button_color = gfx.rgb(110, 160, 255)
	}

	layout.begin(a.ctx.image_width(a.target), a.ctx.image_height(a.target))
	layout.open(
		id:      'root'
		width:   ui.grow()
		height:  ui.grow()
		dir:     .top_to_bottom
		gap:     3.0 * scale
		padding: ui.pad_all(3.0 * scale)
		color:   gfx.rgb(18, 20, 32)
	)
	layout.open(id: 'header', width: ui.grow(), height: ui.fixed(8.0 * scale), color: gfx.rgb(44, 48, 80))
	layout.close()
	layout.open(id: 'body', width: ui.grow(), height: ui.grow(), dir: .left_to_right, gap: 3.0 * scale)
	layout.open(id: 'sidebar', width: ui.fixed(22.0 * scale), height: ui.grow(), color: gfx.rgb(30, 33, 52))
	layout.close()
	layout.open(
		id:      'content'
		width:   ui.grow()
		height:  ui.grow()
		dir:     .top_to_bottom
		gap:     3.0 * scale
		padding: ui.pad_all(3.0 * scale)
		color:   gfx.rgb(24, 26, 42)
	)
	layout.open(
		id:           'card'
		width:        ui.grow()
		height:       ui.percent(a.card_height_fraction)
		color:        gfx.rgb(38, 60, 52)
		border:       1.0 * scale
		border_color: gfx.rgb(90, 180, 120)
	)
	layout.close()
	layout.open(
		id:           c_button_id
		width:        ui.fixed(30.0 * scale)
		height:       ui.fixed(10.0 * scale)
		align_x:      .center
		color:        button_color
		border:       1.0 * scale
		border_color: gfx.rgb(220, 230, 255)
	)
	layout.close()
	layout.close() // content
	layout.close() // body
	layout.close() // root
	layout.end()!

	a.ctx.begin_pass(target: a.target, clear_color: gfx.rgb(0, 0, 0))!
	layout.draw(a.ctx)
	a.ctx.end_pass()
	a.ctx.commit()
}

fn (a &App) print_frame(label string) ! {
	ansi_frame := a.ctx.term_string(a.target)!
	print(ansi_frame)
	context.@allocator.free(ansi_frame.str)
	println('${label}: hovering `${a.ui_layout.top_id()}`, clicks: ${a.button_clicks}\e[K'@temp)
}

fn (a &App) pause_and_rewind_cursor() {
	time.sleep(700 * time.millisecond)
	print('\e[${(c_terminal_height / 2) + 1}A'@temp)
}

fn (a &App) send_pointer(x f32, y f32, is_pressed bool) {
	a.input_state.send_mouse_move(x, y)
	if is_pressed {
		a.input_state.send_mouse_button(.mouse_left, true)
	}
	a.ui_layout.apply_input(a.input_state)
}

fn (a &App) run_terminal() {
	a.frame() or { panic(err.msg()) }
	a.print_frame('frame 1') or { panic(err.msg()) }

	button :: a.ui_layout.element_rect(c_button_id)
	button_center_x :: button.x + (button.w / 2.0)
	button_center_y :: button.y + (button.h / 2.0)

	a.pause_and_rewind_cursor()
	a.send_pointer(button_center_x, button_center_y, false)
	a.frame() or { panic(err.msg()) }
	a.print_frame('frame 2') or { panic(err.msg()) }

	a.pause_and_rewind_cursor()
	a.send_pointer(button_center_x, button_center_y, true)
	a.frame() or { panic(err.msg()) }
	a.print_frame('frame 3') or { panic(err.msg()) }
}

fn (a &App) run_window() {
	window := a.ctx.make_window(
		width:  c_terminal_width * c_window_scale
		height: c_terminal_height * c_window_scale
		title:  'W gfx.ui demo'
	) or {
		println('no compositor: ${err.msg()}'@temp)
		return
	}
	a.ctx.destroy_image(a.target)
	a.target = a.ctx.window_image(window) or { panic(err.msg()) }
	a.element_scale = c_window_scale

	event := input.Event{}
	printed_clicks := 0
	running := true
	run_time := time.new_stopwatch()
	for running && !a.ctx.window_should_close(window) {
		$if @d.auto_quit {
			if run_time.elapsed().seconds() >= f64(@d.auto_quit) {
				break
			}
		}
		a.input_state.new_frame()
		for a.ctx.poll_event(&event) {
			a.input_state.push(event)
			if event.type == .window_close {
				running = false
			}
		}
		if a.input_state.key_pressed(.key_esc) {
			running = false
		}
		a.card_height_fraction += a.input_state.wheel_y() * 0.05
		if a.card_height_fraction < 0.15 {
			a.card_height_fraction = 0.15
		}
		if a.card_height_fraction > 0.8 {
			a.card_height_fraction = 0.8
		}
		a.ui_layout.apply_input(a.input_state)
		a.frame() or { panic(err.msg()) }
		a.ctx.present(window) or { panic(err.msg()) }
		if a.button_clicks != printed_clicks {
			printed_clicks = a.button_clicks
			println('clicks: ${printed_clicks}'@temp)
		}
		time.sleep(10 * time.millisecond)
	}
	a.ctx.close_window(window)
}

fn main() {
	app := new_app() or { panic(err.msg()) }
	is_windowed := false
	args :: arguments(context.temp_allocator)
	for i := 0; i < args.len; i++ {
		if args[i] == '--windowed' {
			is_windowed = true
		}
	}
	if is_windowed {
		app.run_window()
	} else {
		app.run_terminal()
	}
	app.free()
}
