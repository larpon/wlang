libsdl :: $system_library 'libsdl'

struct SDL_Window {} // opaque type

fn SDL_Init(flags u32) bool $foreign libsdl

fn SDL_CreateWindow(title &char, w int, h int, flags u64) &SDL_Window $foreign libsdl

fn SDL_ShowWindow(window &SDL_Window) $foreign libsdl

fn SDL_DestroyWindow(window &SDL_Window) $foreign libsdl

fn SDL_PumpEvents() $foreign libsdl

fn SDL_Delay(ms u32) $foreign libsdl

fn SDL_Quit() $foreign libsdl
