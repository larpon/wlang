// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// Opens an SDL3 window, waits 2 seconds, then closes it.
// Run: cmd/w examples/sdl_window.w
// Requires libSDL3.so next to cmd/w (or at project root).
$import sdl
// SDL3 bindings for W currently requires libSDL3.so next to cmd/w or at @VMODROOT/libSDL3.so

init_video :: 32

fn main() {
	sdl.SDL_Init(init_video)
	win := sdl.SDL_CreateWindow(nil, 640, 480, 0)
	sdl.SDL_ShowWindow(win)
	sdl.SDL_PumpEvents()
	sdl.SDL_Delay(2000)
	sdl.SDL_DestroyWindow(win)
	sdl.SDL_Quit()
}
