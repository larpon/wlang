// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Opens an SDL3 window at *compile time* and waits up to ~3 seconds for a
// mouse click inside it. If clicked in time, the compile-time constant
// `clicked` is true; otherwise false. Runtime code echoes the result.
// NOTE: requires libSDL3.so at project root.
// Compile `w` with `-d code_what_time` to see that code runs in compile time section

libsdl :: $library './libSDL3.so'

struct SDL_Window {} // opaque type
struct SDL_Renderer {} // opaque type
struct SDL_FRect {
	x f32
	y f32
	w f32
	h f32
}

init_video :: 32
// TODO: win_width :: 480 // or win_height, passing at function called at comptime does not work??

fn SDL_Init(flags u32) bool $foreign libsdl
fn SDL_ShowWindow(window &SDL_Window) $foreign libsdl
fn SDL_DestroyWindow(window &SDL_Window) $foreign libsdl
fn SDL_PumpEvents() $foreign libsdl
fn SDL_Delay(ms u32) $foreign libsdl
fn SDL_Quit() $foreign libsdl

fn SDL_CreateWindow(title &char, w int, h int, flags u64) &SDL_Window $foreign libsdl
fn SDL_CreateRenderer(window &SDL_Window, name &char) &SDL_Renderer $foreign libsdl
// TODO: fn SDL_CreateWindowAndRenderer(title &char, width int, height int, window_flags u64, window &&SDL_Window, renderer &&SDL_Renderer) bool $foreign libsdl

fn SDL_SetRenderDrawColor(renderer &SDL_Renderer, r u8, g u8, b u8, a u8) bool $foreign libsdl
fn SDL_RenderClear(renderer &SDL_Renderer) bool $foreign libsdl
fn SDL_RenderFillRect(renderer &SDL_Renderer, rect &SDL_FRect) bool $foreign libsdl
fn SDL_RenderPresent(renderer &SDL_Renderer) bool $foreign libsdl
fn SDL_RenderDebugText(renderer &SDL_Renderer, x f32, y f32, str &char) bool $foreign libsdl

// SDL_GetMouseState returns the current button mask as int (SDL_MouseButtonFlags).
// x and y are optional output pointers; nil skips them.
fn SDL_GetMouseState(x &f32, y &f32) int $foreign libsdl

// wait_for_click opens a small window and polls for a mouse button press for
// up to ~3 seconds (187 frames * 16 ~= 3000ms). Returns `true` if clicked in time.
fn wait_for_click() bool {
	SDL_Init(init_video)

  win := SDL_CreateWindow(c'Compile Time Execution Example', 480, 120, 0)
	renderer := SDL_CreateRenderer(win, nil)
  // TODO: make "&&" SDL_CreateWindowAndRenderer work
	//  win :&SDL_Window: nil
	// renderer :&SDL_Renderer: nil
	//  if !SDL_CreateWindowAndRenderer(c'[Compile Time Execution Example] Click here within 3 seconds!', 480, 120, 0, &win, &renderer) {
	//    println('SDL_CreateWindowAndRenderer failed')
	//    exit(1)
	//  }
	SDL_ShowWindow(win)

	rect := SDL_FRect{
		x: 480 / 4
		y: 30
		w: 480 / 2
		h: 60
	}

	result := false
	frame := 0

	for frame < 187 {
		SDL_PumpEvents()
		buttons := SDL_GetMouseState(nil, nil)
		if buttons > 0 {
			result = true
			break
		}
		frame++
		SDL_Delay(16)

    // Clear to black background
    SDL_SetRenderDrawColor(renderer, 0, 0, 0, 255)
    SDL_RenderClear(renderer)
    // Draw a green rectangle centered in the window
    SDL_SetRenderDrawColor(renderer, 0, 255, 0, 255)
    SDL_RenderFillRect(renderer, rect)

    // Set text color to White
    SDL_SetRenderDrawColor(renderer, 255, 255, 255, 255)
    // SDL3 built-in debug text (X, Y, Text)
    SDL_RenderDebugText(renderer, 480 / 4 - 18, 100, c'Click here within 3 seconds to win!')

    SDL_RenderPresent(renderer)
	}

	SDL_DestroyWindow(win)
	SDL_Quit()
	return result
}

fn main() {
  clicked :: $run wait_for_click()
	if clicked {
		println('You did it!')
	} else {
		println('Aw. Time is up')
	}
}
