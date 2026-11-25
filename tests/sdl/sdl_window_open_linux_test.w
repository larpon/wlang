// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	os: linux
	backends: c, jit // TODO: too slow for the VM
}

$import w
$import w.code
$import w.test.defines

c_sdl_window_w_source :: "
libsdl :: \$library './libSDL3.so'

struct SDL_Window {}
struct SDL_Renderer {}

init_video :u32: 1 << 5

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
	assert SDL_CreateWindowAndRenderer(c'W SDL regression', 320, 240, 0, &win, &renderer)
	assert win != nil
	assert renderer != nil
	id :: SDL_GetWindowID(win)
	assert id != 0
	// Show + pump + small delay so the window is briefly visible (give the API time to paint)
	// It should show a black background with white text 'TEST' centered-ish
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

// interpret_code runs `source` through the full W pipeline on the VM (V's `asserts.interpret_code`).
fn interpret_code(source string) ! {
	res := code.interpret(
		input:     w.Input{
			source: source
			type:   .code
		}
		allocator: context.@allocator
	) or { return error('code interpret failed: ${err.msg()}'@error) }
	defer {
		res.shutdown()
	}
	if res.vm.errors.len > 0 {
		return error(res.vm.errors[0].text)
	}
	if res.result != .ok {
		return error('interpretation of code did not run OK, it returned ${res.result}'@error)
	}
}

fn test_sdl_window_opens() ! {
	defines.set_headless_env()
	interpret_code(c_sdl_window_w_source) or { panic(err.msg()) }
}
