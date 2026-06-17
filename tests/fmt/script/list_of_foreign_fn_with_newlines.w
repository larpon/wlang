// w:fmt off
fn SDL_GetMouseState(x &f32, y &f32) int $foreign libsdl
fn SDL_GetKeyboardState(numkeys &int) &u8 $foreign libsdl
fn SDL_PollEvent(event &void) bool $foreign libsdl

fn SDL_OpenAudioDeviceStream(devid u32, spec &SDL_AudioSpec, cb &void, ud &void) &SDL_AudioStream $foreign libsdl
fn SDL_PutAudioStreamData(stream &SDL_AudioStream, buf &void, len int) bool $foreign libsdl
fn SDL_ResumeAudioStreamDevice(stream &SDL_AudioStream) bool $foreign libsdl

// SDL_EVENT_QUIT == 0x100
event_quit_b0 :: 0
event_quit_b1 :: 1
