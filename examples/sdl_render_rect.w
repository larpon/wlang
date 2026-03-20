// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Opens an SDL3 window, renders a red rectangle, waits 2 seconds, then closes it.
// Run: v run cmd/w.v examples/sdl_render_rect.w
// Requires libSDL3.so next to cmd/w (or at project root).
//
// Note: SDL3 uses SDL_FRect (4x f32 fields) for render geometry. W's FFI does not yet
// support f32 parameters, so SDL_RenderFillRect is called with nil, which fills the
// entire rendering target per SDL3 spec — effectively a full-window red rectangle.
// SDL3 bindings for W - requires libSDL3.so next to cmd/w or at @VMODROOT/libSDL3.so
libsdl :: $system_library 'libsdl'

struct SDL_Window {}   // opaque type
struct SDL_Renderer {} // opaque type

// SDL_INIT_VIDEO flag (0x00000020)
init_video :: 32

fn SDL_Init(flags u32) bool $foreign libsdl

fn SDL_CreateWindow(title &char, w int, h int, flags u64) &SDL_Window $foreign libsdl

// SDL3: second param is renderer name, nil selects the first available renderer
fn SDL_CreateRenderer(window &SDL_Window, name &char) &SDL_Renderer $foreign libsdl

fn SDL_ShowWindow(window &SDL_Window) $foreign libsdl

// SDL3 uses Uint8 (u8) for color channels; u32 works via ABI zero-extension
fn SDL_SetRenderDrawColor(renderer &SDL_Renderer, r u32, g u32, b u32, a u32) bool $foreign libsdl

fn SDL_RenderClear(renderer &SDL_Renderer) bool $foreign libsdl

// rect &void maps to const SDL_FRect*; nil fills the entire rendering target
fn SDL_RenderFillRect(renderer &SDL_Renderer, rect &void) bool $foreign libsdl

fn SDL_RenderPresent(renderer &SDL_Renderer) bool $foreign libsdl

fn SDL_DestroyRenderer(renderer &SDL_Renderer) $foreign libsdl

fn SDL_DestroyWindow(window &SDL_Window) $foreign libsdl

fn SDL_PumpEvents() $foreign libsdl

fn SDL_Delay(ms u32) $foreign libsdl

fn SDL_Quit() $foreign libsdl

fn main() {
	SDL_Init(init_video)
	win := SDL_CreateWindow(nil, 640, 480, 0)
	renderer := SDL_CreateRenderer(win, nil)
	SDL_ShowWindow(win)
	// Clear to black background
	SDL_SetRenderDrawColor(renderer, 0, 0, 0, 255)
	SDL_RenderClear(renderer)
	// Draw red rectangle filling the render target (nil = whole window, see note above)
	SDL_SetRenderDrawColor(renderer, 255, 0, 0, 255)
	SDL_RenderFillRect(renderer, nil)
	SDL_RenderPresent(renderer)
	SDL_PumpEvents()
	SDL_Delay(2000)
	SDL_DestroyRenderer(renderer)
	SDL_DestroyWindow(win)
	SDL_Quit()
}
