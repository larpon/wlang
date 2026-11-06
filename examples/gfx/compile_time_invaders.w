// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// COMPILE TIME INVADERS
// A small game to showcase compile time execution via $run.
// The goal of the game is to shoot at least 1 invader or else the compiler will emit an error.
//
// Controls: arrow keys or mouse to move, space or click to fire.
//
// Compile `w` with `-d code_what_time` to see that code runs in compile time section
$import gfx
$import gfx.font.mini
$import os.input
$import time

win_width :: 480
win_height :: 400

game_timeout :: $if @d.timeout { @d.timeout } $else { 10.0 } // seconds, `-d timeout=N` overrides
result_splash :: $if @d.result_splash { @d.result_splash } $else { 1.5 } // seconds, `-d result_splash=N` overrides

enemy_cols :: 8
enemy_rows :: 3
enemy_count :: 24
enemy_w :: 28
enemy_h :: 14

gap_x :: 48
gap_y :: 28
start_x :: 32
start_y :: 50
player_w :: 36
player_h :: 10
player_y :: 360
bullet_w :: 3
bullet_h :: 10

title :: 'COMPILE TIME INVADERS'
hint_controls :: 'ARROWS/MOUSE: move  SPACE/CLICK: fire'
msg_win :: 'INVASION REPELLED!'
msg_win_sub :: 'Compilation will continue...'
msg_lose :: 'EARTH HAS FALLEN...'
msg_lose_sub :: 'Compilation will FAIL...'

row_colors :[enemy_rows]gfx.Color: [
	// enemy colors by row
	gfx.rgb(255, 50, 50),
	gfx.rgb(50, 255, 50),
	gfx.rgb(50, 150, 255),
]

// compile_time_invaders runs the game and returns the number of kills.
fn compile_time_invaders() int {
	ctx := gfx.new() or { panic(err.msg()) }
	window := ctx.make_window(width: win_width, height: win_height, title: title) or {
		println('no window system: skipping (${err.msg()})')
		ctx.free()
		return 0
	}
	target := ctx.window_image(window) or { panic(err.msg()) }
	input_state := input.new() or { panic(err.msg()) }
	event := input.Event{}

	alive := [enemy_count]bool{}
	for i := 0; i < enemy_count; i++ {
		alive[i] = true
	}

	fleet_x := 0
	fleet_y := 0
	fleet_dir := 1
	player_x := win_width / 2 - player_w / 2
	bullet_x := 0
	bullet_y := 0
	bullet_on := false
	kills := 0
	remaining := enemy_count
	prev_pointer_x :f32= -1.0
	should_quit := false

	run_time := time.new_stopwatch()
	for !ctx.window_should_close(window) {
		elapsed :: run_time.elapsed().seconds()
		if elapsed >= f64(game_timeout) {
			break
		}
		input_state.new_frame()
		for ctx.poll_event(&event) {
			input_state.push(event)
			if event.type == .window_close {
				should_quit = true
			}
		}

		// --- Input ---
		if should_quit || input_state.key_down(.key_esc) {
			break
		}
		if input_state.key_down(.key_left) {
			player_x = player_x - 4
		}
		if input_state.key_down(.key_right) {
			player_x = player_x + 4
		}
		pointer_x :: input_state.pointer_x()
		if prev_pointer_x >= 0.0 && pointer_x != prev_pointer_x {
			player_x = int(pointer_x) - player_w / 2
		}
		prev_pointer_x = pointer_x
		if player_x < 0 {
			player_x = 0
		}
		if player_x > win_width - player_w {
			player_x = win_width - player_w
		}

		// Fire on space or click (edge-triggered)
		fire :: input_state.key_pressed(.key_space) || input_state.button_pressed(.mouse_left)
		if fire && !bullet_on {
			bullet_on = true
			bullet_x = player_x + player_w / 2 - bullet_w / 2
			bullet_y = player_y - bullet_h
		}

		// --- Update ---

		// Move bullet upward
		if bullet_on {
			bullet_y = bullet_y - 5
			if bullet_y < -10 {
				bullet_on = false
			}
		}

		// Collision: bullet vs enemies
		if bullet_on {
			for j := 0; j < enemy_count; j++ {
				if alive[j] {
					row :: j / enemy_cols
					col :: j - row * enemy_cols
					ex :: start_x + col * gap_x + fleet_x
					ey :: start_y + row * gap_y + fleet_y
					if bullet_x + bullet_w > ex && bullet_x < ex + enemy_w && bullet_y + bullet_h > ey && bullet_y < ey + enemy_h {
						alive[j] = false
						bullet_on = false
						kills = kills + 1
						remaining = remaining - 1
					}
				}
			}
		}

		// All enemies destroyed
		if remaining == 0 {
			break
		}

		// Move fleet horizontally, bounce and descend
		fleet_x = fleet_x + fleet_dir
		right_edge :: start_x + (enemy_cols - 1) * gap_x + enemy_w + fleet_x
		if right_edge > win_width - 8 && fleet_dir > 0 {
			fleet_dir = -1
			fleet_y = fleet_y + 10
		}
		left_edge :: start_x + fleet_x
		if left_edge < 8 && fleet_dir < 0 {
			fleet_dir = 1
			fleet_y = fleet_y + 10
		}

		// Enemies reached player - invasion succeeds, player loses
		bottom :: start_y + (enemy_rows - 1) * gap_y + enemy_h + fleet_y
		if bottom > player_y {
			kills = 0
			break
		}

		ctx.begin_pass(target: target, clear_color: gfx.rgb(0, 0, 16)) or { panic(err.msg()) }

		mini.draw_text(ctx, title, 160, 12)

		for k := 0; k < enemy_count; k++ {
			if alive[k] {
				row :: k / enemy_cols
				col :: k - row * enemy_cols
				ctx.set_color(row_colors[row])
				ctx.fill_rect(start_x + col * gap_x + fleet_x, start_y + row * gap_y + fleet_y, enemy_w, enemy_h)
			}
		}

		// Player ship
		ctx.set_color(gfx.rgb(255, 255, 255))
		ctx.fill_rect(player_x, player_y, player_w, player_h)

		if bullet_on {
			ctx.set_color(gfx.rgb(255, 255, 0))
			ctx.fill_rect(bullet_x, bullet_y, bullet_w, bullet_h)
		}

		// Kills/score indicator (gold dots, top-left)
		ctx.set_color(gfx.rgb(255, 200, 0))
		for m := 0; m < kills; m++ {
			ctx.fill_rect(10 + m * 8, 12, 5, 5)
		}

		// Timer bar (shrinks as time runs out)
		time_left :: f64(game_timeout) - elapsed
		ctx.set_color(gfx.rgb(40, 40, 160))
		ctx.fill_rect(0, win_height - 3, int(time_left * f64(win_width) / f64(game_timeout)), 3)

		mini.draw_text(ctx, hint_controls, 120, win_height - 16, color: gfx.rgb(100, 100, 100))

		ctx.end_pass()
		ctx.commit()
		ctx.present(window) or { panic(err.msg()) }
	}

	// --- Result splash ---
	won :: kills > 0
	splash_time := time.new_stopwatch()
	for !should_quit && !ctx.window_should_close(window) && splash_time.elapsed().seconds() < f64(result_splash) {
		for ctx.poll_event(&event) {
			if event.type == .window_close {
				should_quit = true
			}
		}
		clear_color :: if won { gfx.rgb(0, 30, 0) } else { gfx.rgb(40, 0, 0) }
		ctx.begin_pass(target: target, clear_color: clear_color) or { panic(err.msg()) }
		if won {
			mini.draw_text(ctx, msg_win, 168, 180)
			mini.draw_text(ctx, msg_win_sub, 128, 210)
		} else {
			mini.draw_text(ctx, msg_lose, 164, 180)
			mini.draw_text(ctx, msg_lose_sub, 144, 210)
		}
		ctx.end_pass()
		ctx.commit()
		ctx.present(window) or { panic(err.msg()) }
	}

	input_state.free()
	ctx.close_window(window)
	ctx.free()
	return kills
}

amount_killed :: $run compile_time_invaders()

$if amount_killed == 0 {
	$error('MISSION FAILED: The invaders win. Destroy all invaders or survive until time runs out to compile this program.')
}

fn main() {
	println('Invasion repelled! The code compiles.')
}
