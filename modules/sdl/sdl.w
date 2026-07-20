libsdl :: $library './libSDL3.so'

$c libsdl {
	#include <SDL3/SDL.h>
	$flag .ld -lSDL3
}

@[foreign: libsdl]
pub struct SDL_Window {} // opaque type

fn SDL_Init(flags u32) bool $foreign libsdl

fn SDL_CreateWindow(title &char, w int, h int, flags u64) &SDL_Window $foreign libsdl
pub fn create_window(title &char, w int, h int, flags u64) &SDL_Window {
	return SDL_CreateWindow(title, w, h, flags)
}

fn SDL_ShowWindow(window &SDL_Window) $foreign libsdl

fn SDL_DestroyWindow(window &SDL_Window) $foreign libsdl

fn SDL_PumpEvents() $foreign libsdl

fn SDL_Delay(ms u32) $foreign libsdl

// SDL_GetTicks returns milliseconds elapsed since SDL_Init.
fn SDL_GetTicks() u64 $foreign libsdl

fn SDL_Quit() $foreign libsdl
