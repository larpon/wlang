// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// COMPILE TIME INVADERS
// A small SDL3 based game to showcase compile time execution via $run.
// The goal of the game is to shoot at least 1 invader or else the compiler will emit an error.
//
// Controls: arrow keys or mouse to move, space or click to fire.
//
// NOTE: requires libSDL3.so at project root.
// Compile `w` with `-d code_what_time` to see that code runs in compile time section

libsdl :: $library './libSDL3.so'
$c libsdl {
	#include <SDL3/SDL.h>
	$flag .ld -lSDL3
}

libc :: $system_library 'libc'

struct SDL_Window {}

struct SDL_Renderer {}

struct SDL_FRect {
	x f32
	y f32
	w f32
	h f32
}

init_video :u32: 1 << 5
win_width :: 480
win_height :: 400

fn seconds_to_ms(s f32) u64 {
	return u64(s * 1000.0)
}

// Override with: cmd/wlang -d timeout=15.0 examples/sdl_compile_time_invaders.w
game_timeout :: $if @d.timeout { @d.timeout } $else { 10.0 }
game_ms :: $run seconds_to_ms(game_timeout)
// Override the result splash duration with: cmd/wlang -d result_splash=0.2 examples/sdl_compile_time_invaders.w
result_splash :: $if @d.result_splash { @d.result_splash } $else { 1.5 }
splash_ms :: $run seconds_to_ms(result_splash)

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

key_left :: 80
key_right :: 79
key_space :: 44
key_escape :: 41

title :: 'COMPILE TIME INVADERS'
hint_controls :: 'ARROWS/MOUSE: move  SPACE/CLICK: fire'
msg_win :: 'INVASION REPELLED!'
msg_win_sub :: 'Compilation will continue...'
msg_lose :: 'EARTH HAS FALLEN...'
msg_lose_sub :: 'Compilation will FAIL...'

fn SDL_Init(flags u32) bool $foreign libsdl
fn SDL_ShowWindow(window &SDL_Window) $foreign libsdl
fn SDL_DestroyWindow(window &SDL_Window) $foreign libsdl
fn SDL_PumpEvents() $foreign libsdl
fn SDL_SetRenderVSync(renderer &SDL_Renderer, vsync int) bool $foreign libsdl
fn SDL_GetTicks() u64 $foreign libsdl
fn SDL_Quit() $foreign libsdl

fn SDL_CreateWindowAndRenderer(title &char, width int, height int, window_flags u64, window &&SDL_Window, renderer &&SDL_Renderer) bool $foreign libsdl

fn SDL_SetRenderDrawColor(renderer &SDL_Renderer, r u8, g u8, b u8, a u8) bool $foreign libsdl
fn SDL_RenderClear(renderer &SDL_Renderer) bool $foreign libsdl
fn SDL_RenderFillRect(renderer &SDL_Renderer, rect &SDL_FRect) bool $foreign libsdl
fn SDL_RenderPresent(renderer &SDL_Renderer) bool $foreign libsdl
fn SDL_RenderDebugText(renderer &SDL_Renderer, x f32, y f32, str &char) bool $foreign libsdl
fn SDL_GetMouseState(x &f32, y &f32) int $foreign libsdl
fn SDL_GetKeyboardState(numkeys &int) &u8 $foreign libsdl

fn malloc(size int) &void $foreign libc
fn free(ptr &void) $foreign libc

// compile_time_invaders runs the game and returns the number of kills.
fn compile_time_invaders() int {
	SDL_Init(init_video)

	win :&SDL_Window: nil
	ren :&SDL_Renderer: nil
	if !SDL_CreateWindowAndRenderer(title.str, win_width, win_height, 0, &win, &ren) {
		panic('SDL_CreateWindowAndRenderer failed')
	}
	SDL_ShowWindow(win)
	SDL_SetRenderVSync(ren, 1)

	// Alive flags: 1 byte per enemy (1 = alive, 0 = dead)
	alive := malloc(enemy_count)
	i := 0
	for i < enemy_count {
		alive[i] = 1
		i++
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
	fire_was := false
	prev_mx :f32= -1.0

	keys :: SDL_GetKeyboardState(nil)
	start :: SDL_GetTicks()
	now := start

	for {
		now = SDL_GetTicks()
		if now - start >= game_ms {
			break
		}
		SDL_PumpEvents()

		// --- Input ---
		if keys[key_escape] > 0 {
			break
		}
		if keys[key_left] > 0 {
			player_x = player_x - 4
		}
		if keys[key_right] > 0 {
			player_x = player_x + 4
		}
		if player_x < 0 {
			player_x = 0
		}
		if player_x > win_width - player_w {
			player_x = win_width - player_w
		}

		mx :f32: 0.0
		my :f32: 0.0
		btns :: SDL_GetMouseState(&mx, &my)
		if prev_mx >= 0.0 && mx != prev_mx {
			player_x = int(mx) - player_w / 2
		}
		prev_mx = mx

		// Fire on space or click (edge-triggered)
		fire :: keys[key_space] > 0 || btns > 0
		if fire && !fire_was && !bullet_on {
			bullet_on = true
			bullet_x = player_x + player_w / 2 - bullet_w / 2
			bullet_y = player_y - bullet_h
		}
		fire_was = fire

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
			j := 0
			for j < enemy_count {
				if alive[j] == 1 {
					row :: j / enemy_cols
					col :: j - row * enemy_cols
					ex :: start_x + col * gap_x + fleet_x
					ey :: start_y + row * gap_y + fleet_y
					if bullet_x + bullet_w > ex && bullet_x < ex + enemy_w && bullet_y + bullet_h > ey && bullet_y < ey + enemy_h {
						alive[j] = 0
						bullet_on = false
						kills = kills + 1
						remaining = remaining - 1
					}
				}
				j++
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

		SDL_SetRenderDrawColor(ren, 0, 0, 16, 255)
		SDL_RenderClear(ren)

		// Title
		SDL_SetRenderDrawColor(ren, 255, 255, 255, 255)
		SDL_RenderDebugText(ren, 160, 12, title.str)

		// Enemies (colored by row: red, green, blue)
		k := 0
		for k < enemy_count {
			if alive[k] == 1 {
				kr :: k / enemy_cols
				kc :: k - kr * enemy_cols
				kx := start_x + kc * gap_x + fleet_x
				ky := start_y + kr * gap_y + fleet_y
				if kr == 0 {
					SDL_SetRenderDrawColor(ren, 255, 50, 50, 255)
				}
				if kr == 1 {
					SDL_SetRenderDrawColor(ren, 50, 255, 50, 255)
				}
				if kr == 2 {
					SDL_SetRenderDrawColor(ren, 50, 150, 255, 255)
				}
				er := SDL_FRect{x: kx, y: ky, w: enemy_w, h: enemy_h}
				SDL_RenderFillRect(ren, &er)
			}
			k++
		}

		// Player ship (white)
		SDL_SetRenderDrawColor(ren, 255, 255, 255, 255)
		pr := SDL_FRect{x: player_x, y: player_y, w: player_w, h: player_h}
		SDL_RenderFillRect(ren, &pr)

		// Bullet (yellow)
		if bullet_on {
			SDL_SetRenderDrawColor(ren, 255, 255, 0, 255)
			br := SDL_FRect{x: bullet_x, y: bullet_y, w: bullet_w, h: bullet_h}
			SDL_RenderFillRect(ren, &br)
		}

		// Kills/score indicator (gold dots, top-left)
		m := 0
		for m < kills {
			SDL_SetRenderDrawColor(ren, 255, 200, 0, 255)
			dot := SDL_FRect{x: 10 + m * 8, y: 12, w: 5, h: 5}
			SDL_RenderFillRect(ren, &dot)
			m++
		}

		// Timer bar (shrinks as time runs out)
		elapsed :: now - start
		trem_ms := game_ms - elapsed
		tw := int(trem_ms) * win_width / int(game_ms)
		SDL_SetRenderDrawColor(ren, 40, 40, 160, 255)
		tb := SDL_FRect{x: 0, y: win_height - 3, w: tw, h: 3}
		SDL_RenderFillRect(ren, &tb)

		// Controls hint
		SDL_SetRenderDrawColor(ren, 100, 100, 100, 255)
		SDL_RenderDebugText(ren, 120, win_height - 16, hint_controls.str)

		SDL_RenderPresent(ren)
	}

	// --- Result splash (~1.5 seconds) ---
	won :: kills > 0
	splash_start :: SDL_GetTicks()
	for SDL_GetTicks() - splash_start < splash_ms {
		SDL_PumpEvents()
		if won {
			SDL_SetRenderDrawColor(ren, 0, 30, 0, 255)
		} else {
			SDL_SetRenderDrawColor(ren, 40, 0, 0, 255)
		}
		SDL_RenderClear(ren)
		SDL_SetRenderDrawColor(ren, 255, 255, 255, 255)
		if won {
			SDL_RenderDebugText(ren, 168, 180, msg_win.str)
			SDL_RenderDebugText(ren, 128, 210, msg_win_sub.str)
		} else {
			SDL_RenderDebugText(ren, 164, 180, msg_lose.str)
			SDL_RenderDebugText(ren, 144, 210, msg_lose_sub.str)
		}
		SDL_RenderPresent(ren)
	}

	free(alive)
	SDL_DestroyWindow(win)
	SDL_Quit()
	return kills
}

amount_killed :: $run compile_time_invaders()

$if amount_killed == 0 {
	$error('MISSION FAILED: The invaders win. Destroy all invaders or survive until time runs out to compile this program.')
}

fn main() {
	println('Invasion repelled! The code compiles.')
}
