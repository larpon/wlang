// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import os
import w
import w.asserts

const c_sdl_window_w_source = "
libsdl :: \$library './libSDL3.so'

struct SDL_Window {}
struct SDL_Renderer {}

init_video :: 1 << 5

fn SDL_Init(flags u32) bool \$foreign libsdl
fn SDL_CreateWindowAndRenderer(title &char, width int, height int, window_flags u64, window &&SDL_Window, renderer &&SDL_Renderer) bool \$foreign libsdl
fn SDL_ShowWindow(window &SDL_Window) \$foreign libsdl
fn SDL_DestroyWindow(window &SDL_Window) \$foreign libsdl
fn SDL_GetWindowID(window &SDL_Window) u32 \$foreign libsdl
fn SDL_PumpEvents() \$foreign libsdl
fn SDL_Delay(ms u32) \$foreign libsdl
fn SDL_Quit() \$foreign libsdl
fn SDL_SetRenderDrawColor(renderer &SDL_Renderer, r u8, g u8, b u8, a u8) bool \$foreign libsdl
fn SDL_RenderClear(renderer &SDL_Renderer) bool \$foreign libsdl
fn SDL_RenderPresent(renderer &SDL_Renderer) bool \$foreign libsdl
fn SDL_RenderDebugText(renderer &SDL_Renderer, x f32, y f32, str &char) bool \$foreign libsdl

fn main() {
	SDL_Init(init_video)
	win :&SDL_Window: nil
	renderer :&SDL_Renderer: nil
	ok := SDL_CreateWindowAndRenderer(c'W SDL regression', 320, 240, 0, &win, &renderer)
	assert ok
	assert win != nil
	assert renderer != nil
	id := SDL_GetWindowID(win)
	assert id != 0
	// Show + pump + small delay so the window is briefly visible (~500ms total,
	// in 50ms increments to give the compositor time to paint). Each frame
	// clears to black and draws 'TEST' centered-ish in white via SDL3's built-in
	// debug text renderer.
	SDL_ShowWindow(win)
	frame := 0
	for frame < 10 {
		SDL_PumpEvents()
		SDL_SetRenderDrawColor(renderer, 0, 0, 0, 255)
		SDL_RenderClear(renderer)
		SDL_SetRenderDrawColor(renderer, 255, 255, 255, 255)
		SDL_RenderDebugText(renderer, 144, 116, c'TEST')
		SDL_RenderPresent(renderer)
		SDL_Delay(50)
		frame++
	}
	SDL_DestroyWindow(win)
	SDL_Quit()
}
"

fn test_sdl_window_opens() {
	$if linux {
		if !os.exists('libSDL3.so') {
			eprintln('[SKIP] test_sdl_window_opens: libSDL3.so not at CWD ${os.getwd()}')
			return
		}
		if os.getenv('DISPLAY') == '' && os.getenv('WAYLAND_DISPLAY') == '' {
			eprintln('[SKIP] test_sdl_window_opens: no DISPLAY / WAYLAND_DISPLAY')
			return
		}
		asserts.interpret_code(c_sdl_window_w_source, std: w.Std.err) or { panic(err.msg()) }
	}
}
