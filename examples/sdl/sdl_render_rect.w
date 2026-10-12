// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Opens an SDL3 window, renders a red rectangle, waits 2 seconds, then closes it.
// Run: v run cmd/wlang.v examples/sdl_render_rect.w
// Requires libSDL3.so at project root.
libsdl :: $library './libSDL3.so'

// C backend (`-b c`): use the real SDL3 declarations + link the system SDL3.
$c libsdl {
	#include <SDL3/SDL.h>
	$flag .ld -lSDL3
}

@[foreign: libsdl; typedef]
struct SDL_Window {} // opaque type

@[foreign: libsdl; typedef]
struct SDL_Renderer {} // opaque type

// SDL_FRect: SDL3 floating-point rectangle (x, y, w, h)
@[foreign: libsdl; typedef]
struct SDL_FRect {
	x f32
	y f32
	w f32
	h f32
}

// SDL_INIT_VIDEO flag (0x00000020)
init_video :: u32(1 << 5)
win_width :: 640
win_height :: 480

fn SDL_Init(flags u32) bool $foreign libsdl

fn SDL_CreateWindow(title &char, w int, h int, flags u64) &SDL_Window $foreign libsdl

// SDL3: second param is renderer name, nil selects the first available renderer
fn SDL_CreateRenderer(window &SDL_Window, name &char) &SDL_Renderer $foreign libsdl

fn SDL_ShowWindow(window &SDL_Window) $foreign libsdl

fn SDL_SetRenderDrawColor(renderer &SDL_Renderer, r u8, g u8, b u8, a u8) bool $foreign libsdl

fn SDL_RenderClear(renderer &SDL_Renderer) bool $foreign libsdl

fn SDL_RenderFillRect(renderer &SDL_Renderer, rect &SDL_FRect) bool $foreign libsdl

fn SDL_RenderPresent(renderer &SDL_Renderer) bool $foreign libsdl

fn SDL_DestroyRenderer(renderer &SDL_Renderer) $foreign libsdl

fn SDL_DestroyWindow(window &SDL_Window) $foreign libsdl

fn SDL_PumpEvents() $foreign libsdl

fn SDL_Delay(ms u32) $foreign libsdl

fn SDL_Quit() $foreign libsdl

fn main() {
	SDL_Init(init_video)
	win := SDL_CreateWindow(c'Hello from W via SDL', win_width, win_height, 0)
	renderer := SDL_CreateRenderer(win, nil)
	SDL_ShowWindow(win)
	// Clear to black background
	SDL_SetRenderDrawColor(renderer, 0, 0, 0, 255)
	SDL_RenderClear(renderer)
	// Draw a red rectangle centered in the 640x480 window
	SDL_SetRenderDrawColor(renderer, 255, 0, 0, 255)
	rect := SDL_FRect{
		x: win_width / 4
		y: win_height / 4
		w: win_width / 2
		h: win_height / 2
	}
	SDL_RenderFillRect(renderer, &rect)
	SDL_RenderPresent(renderer)
	SDL_PumpEvents()
	SDL_Delay(2000)
	SDL_DestroyRenderer(renderer)
	SDL_DestroyWindow(win)
	SDL_Quit()
}
