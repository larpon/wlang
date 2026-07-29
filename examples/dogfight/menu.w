// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
menu_rows :: 5
menu_row_accel :: 0
menu_row_collide :: 1
menu_row_bombs :: 2
menu_row_altitude :: 3
menu_row_start :: 4

menu_bg_r :: u8(0xAA)
menu_bg_g :: u8(0xAA)
menu_bg_b :: u8(0xCC)

menu_y_title :: 13
menu_y_written :: 28
menu_y_amos :: 39
menu_y_info :: 62
menu_y_select :: 98
menu_y_options :: 114

menu_line_pitch :: 10

struct Menu {
	row     int
	opts    Options
	started bool
}

fn make_menu() Menu {
	return Menu{
		row:  menu_row_start
		opts: Options{
			auto_throttle:  true
			air_collisions: false
			two_bombs:      false
			max_altitude:   true
		}
	}
}

fn (m &Menu) label(row int) string {
	if row == menu_row_accel {
		if m.opts.auto_throttle {
			return 'Automatic acceleration'
		}
		return 'Manual acceleration'
	}
	if row == menu_row_collide {
		if m.opts.air_collisions {
			return 'Air-to-air collisions'
		}
		return 'No air-to-air collisions'
	}
	if row == menu_row_bombs {
		if m.opts.two_bombs {
			return 'Two bombs'
		}
		return 'Unlimited bombs'
	}
	if row == menu_row_altitude {
		if m.opts.max_altitude {
			return 'Maximum altitude'
		}
		return 'No maximum altitude'
	}
	return 'START'
}

fn (m &Menu) toggle() {
	if m.row == menu_row_accel {
		m.opts.auto_throttle = !m.opts.auto_throttle
		return
	}
	if m.row == menu_row_collide {
		m.opts.air_collisions = !m.opts.air_collisions
		return
	}
	if m.row == menu_row_bombs {
		m.opts.two_bombs = !m.opts.two_bombs
		return
	}
	if m.row == menu_row_altitude {
		m.opts.max_altitude = !m.opts.max_altitude
		return
	}
	m.started = true
}

// up moves the cursor one row up.
fn (m &Menu) up() {
	m.row = m.row - 1
	if m.row < 0 {
		m.row = menu_rows - 1
	}
}

// down moves the cursor one row down.
fn (m &Menu) down() {
	m.row = m.row + 1
	if m.row >= menu_rows {
		m.row = 0
	}
}

fn (a &App) draw_menu() {
	set_color(a.ren, menu_bg_r, menu_bg_g, menu_bg_b)
	fill_rect(a.ren, 0.0, 0.0, f32(screen_w), f32(view_h))

	set_color(a.ren, 0xCC, 0xCC, 0xDD)
	fill_rect(a.ren, 0.0, 0.0, f32(screen_w), 1.0)

	text_centred(a.ren, menu_y_title, '*** Dogfight V1.1 ***', 0xFF, 0x11, 0x00)
	text_at(a.ren, 45, menu_y_written, 'Written by Richard Ling using', 0xFF, 0xEE, 0x00)
	// AMOS logo
	a.assets.draw_icon(a.ren, icon_amos, f32((screen_w - 64) / 2), f32(menu_y_amos))

	text_centred(a.ren, menu_y_info, 'This is a two player game,', 0xFF, 0xEE, 0x00)
	text_at(a.ren, 4, menu_y_info + menu_line_pitch, 'You will need a joystick in both ports.', 0xFF, 0xEE, 0x00)
	text_at(a.ren, 7, menu_y_info + menu_line_pitch * 2, 'See file Dogfight.doc for instructions', 0xFF, 0xEE, 0x00)
	text_centred(a.ren, menu_y_select, '(Select with joystick 1)', 0xFF, 0xEE, 0x00)

	for row := 0; row < menu_rows; row++ {
		y :: menu_y_options + row * menu_line_pitch
		label :: a.menu.label(row)

		if row == a.menu.row {
			text_centred(a.ren, y, label, 0xFF, 0x11, 0x00)
		} else {
			text_centred(a.ren, y, label, 0x55, 0x55, 0x77)
		}
	}

	a.draw_panel_tex()
}
