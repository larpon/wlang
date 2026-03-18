// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Opens an SDL3 window, waits 2 seconds, then closes it.
// Run: cmd/w examples/sdl_window.w
// Requires libSDL3.so next to cmd/w (or at project root).
// $import sdl
// SDL3 bindings for W - requires libSDL3.so next to cmd/w or at @VMODROOT/libSDL3.so
libsdl :: $system_library 'libsdl'

// @[noinit; typedef]
struct SDL_Window {} // opaque type

// SDL_INIT_VIDEO flag (0x00000020)
init_video :: 32

fn SDL_Init(flags u32) bool $foreign libsdl

fn SDL_CreateWindow(title &char, w int, h int, flags u64) &SDL_Window $foreign libsdl

fn SDL_ShowWindow(window &SDL_Window) $foreign libsdl

fn SDL_DestroyWindow(window &SDL_Window) $foreign libsdl

fn SDL_PumpEvents() $foreign libsdl

fn SDL_Delay(ms u32) $foreign libsdl

fn SDL_Quit() $foreign libsdl

fn main() {
	SDL_Init(init_video)
	win := SDL_CreateWindow(nil, 640, 480, 0)
	SDL_ShowWindow(win)
	SDL_PumpEvents()
	SDL_Delay(2000)
	SDL_DestroyWindow(win)
	SDL_Quit()
}
