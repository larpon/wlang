libsdl :: $system_library 'libSDL3'

$if @os.macos {
	// SDL builds install to `/usr/local`
	$c libsdl {
		#include <SDL3/SDL.h>
		$flag .c -I/usr/local/include
		$flag .ld -L/usr/local/lib
		$flag .ld -lSDL3
	}
} $else {
	$c libsdl {
		#include <SDL3/SDL.h>
		$flag .ld -lSDL3
	}
}

@[foreign: libsdl; typedef]
struct SDL_Window {}

pub alias Window = SDL_Window

@[foreign: libsdl; typedef]
struct SDL_Renderer {}

pub alias Renderer = SDL_Renderer

@[foreign: libsdl; typedef]
struct SDL_Texture {}

pub alias Texture = SDL_Texture

@[foreign: libsdl; typedef]
struct SDL_Surface {}

pub alias Surface = SDL_Surface

@[foreign: libsdl; typedef]
struct SDL_Palette {}

pub alias Palette = SDL_Palette

@[foreign: libsdl; typedef]
struct SDL_Color {
	r u8
	g u8
	b u8
	a u8
}

pub alias Color = SDL_Color

@[foreign: libsdl; typedef]
struct SDL_FRect {
	x f32
	y f32
	w f32
	h f32
}

pub alias FRect = SDL_FRect

@[foreign: libsdl; typedef]
struct SDL_Rect {
	x int
	y int
	w int
	h int
}

pub alias Rect = SDL_Rect

@[foreign: libsdl; typedef]
struct SDL_AudioStream {}

pub alias AudioStream = SDL_AudioStream

// @[foreign: libsdl]
// TODO: the `@[foreign]` is merely for consistency and internal compiler checks.
// This enum is not foreign, as it pure W code... Decide what we want here. It would make sense that `@[foreign]` was
// needed if we had the equivalent of V's `unknown = C.SDL_AudioFormatUnknown` that allows the C compiler to resolve the value...
// But that will not work if users want to mix enum values from other C libs, unlikely but could be a thing...
pub enum AudioFormat {
	unknown = 0x0000
	u8      = 0x0008
	s8      = 0x8008
	s16le   = 0x8010
	s16be   = 0x9010
	s32le   = 0x8020
	s32be   = 0x9020
	f32le   = 0x8120
	f32be   = 0x9120
}

// pub alias AudioFormat = SDL_AudioFormat

@[foreign: libsdl; typedef]
struct SDL_AudioSpec {
	format   AudioFormat
	channels int
	freq     int
}

pub alias AudioSpec = SDL_AudioSpec

@[foreign: libsdl; typedef]
struct SDL_KeyboardEvent {
	type      u32
	reserved  u32
	timestamp u64
	windowID  u32
	which     u32
	scancode  u32
	key       u32
	mod       u16
	raw       u16
	down      bool
	repeat    bool
}

pub alias KeyboardEvent = SDL_KeyboardEvent

@[foreign: libsdl; size: 128; typedef]
union SDL_Event {
	type u32
	key  SDL_KeyboardEvent
}

pub alias Event = SDL_Event
// SDL_INIT_VIDEO / SDL_INIT_AUDIO, from `SDL_init.h`.
pub init_video :: u32(1 << 5)
pub init_audio :: u32(1 << 4)

// SDL_PIXELFORMAT_INDEX8, from `SDL_pixels.h`. One byte per pixel, looked up in the surface palette.
pub pixelformat_index8 :: u32(0x13000801)

// SDL_PIXELFORMAT_ARGB8888, from `SDL_pixels.h`. One `u32` per pixel, `0xAARRGGBB`.
pub pixelformat_argb8888 :: u32(0x16362004)

// SDL_TextureAccess, from `SDL_render.h`. A `textureaccess_streaming` texture is updated often.
pub textureaccess_static :: 0
pub textureaccess_streaming :: 1
pub textureaccess_target :: 2

// SDL_ScaleMode, from `SDL_surface.h`. Pixel art wants `scalemode_nearest`; SDL defaults to linear.
pub scalemode_nearest :: 0
pub scalemode_linear :: 1

// SDL_BLENDMODE_BLEND
pub blendmode_blend :: u32(1)

pub blendmode_add :: u32(2)

pub button_left_mask :: u32(1)
pub button_right_mask :: u32(4)

// SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK
pub audio_device_default_playback :: u32(0xFFFFFFFF)

pub event_quit :: u32(0x100)
pub event_key_down :: u32(0x300)
pub event_key_up :: u32(0x301)

pub scancode_escape :: 41

fn SDL_Init(flags u32) bool $foreign libsdl

pub fn init(flags u32) bool {
	return SDL_Init(flags)
}

fn SDL_Quit() $foreign libsdl

pub fn quit() {
	SDL_Quit()
}

fn SDL_GetError() &char $foreign libsdl

pub fn get_error() &char {
	return SDL_GetError()
}

fn SDL_CreateWindow(title &char, w int, h int, flags u64) &SDL_Window $foreign libsdl

pub fn create_window(title &char, w int, h int, flags u64) &Window {
	return SDL_CreateWindow(title, w, h, flags)
}

fn SDL_CreateWindowAndRenderer(title &char, w int, h int, flags u64, window &&SDL_Window, renderer &&SDL_Renderer) bool $foreign libsdl

pub fn create_window_and_renderer(title &char, w int, h int, flags u64, window &&Window, renderer &&Renderer) bool {
	return SDL_CreateWindowAndRenderer(title, w, h, flags, window, renderer)
}

fn SDL_ShowWindow(window &SDL_Window) $foreign libsdl

pub fn show_window(window &Window) {
	SDL_ShowWindow(window)
}

fn SDL_DestroyWindow(window &SDL_Window) $foreign libsdl

pub fn destroy_window(window &Window) {
	SDL_DestroyWindow(window)
}

fn SDL_DestroyRenderer(renderer &SDL_Renderer) $foreign libsdl

pub fn destroy_renderer(renderer &Renderer) {
	SDL_DestroyRenderer(renderer)
}

fn SDL_SetRenderDrawColor(renderer &SDL_Renderer, r u8, g u8, b u8, a u8) bool $foreign libsdl

pub fn set_render_draw_color(renderer &Renderer, r u8, g u8, b u8, a u8) bool {
	return SDL_SetRenderDrawColor(renderer, r, g, b, a)
}

fn SDL_SetRenderScale(renderer &SDL_Renderer, sx f32, sy f32) bool $foreign libsdl

pub fn set_render_scale(renderer &Renderer, sx f32, sy f32) bool {
	return SDL_SetRenderScale(renderer, sx, sy)
}

fn SDL_GetCurrentRenderOutputSize(renderer &SDL_Renderer, w &int, h &int) bool $foreign libsdl

pub fn get_current_render_output_size(renderer &Renderer, w &int, h &int) bool {
	return SDL_GetCurrentRenderOutputSize(renderer, w, h)
}

fn SDL_RenderClear(renderer &SDL_Renderer) bool $foreign libsdl

pub fn render_clear(renderer &Renderer) bool {
	return SDL_RenderClear(renderer)
}

fn SDL_RenderPresent(renderer &SDL_Renderer) bool $foreign libsdl

pub fn render_present(renderer &Renderer) bool {
	return SDL_RenderPresent(renderer)
}

fn SDL_PumpEvents() $foreign libsdl

pub fn pump_events() {
	SDL_PumpEvents()
}

fn SDL_PollEvent(event &SDL_Event) bool $foreign libsdl

pub fn poll_event(event &Event) bool {
	return SDL_PollEvent(event)
}

fn SDL_GetKeyboardState(numkeys &int) &u8 $foreign libsdl

pub fn get_keyboard_state(numkeys &int) &u8 {
	return SDL_GetKeyboardState(numkeys)
}

fn SDL_Delay(ms u32) $foreign libsdl

pub fn delay(ms u32) {
	SDL_Delay(ms)
}

// SDL_GetTicks returns milliseconds elapsed since SDL_Init.
fn SDL_GetTicks() u64 $foreign libsdl

pub fn get_ticks() u64 {
	return SDL_GetTicks()
}

fn SDL_GetMouseState(x &f32, y &f32) u32 $foreign libsdl

pub fn get_mouse_state(x &f32, y &f32) u32 {
	return SDL_GetMouseState(x, y)
}

fn SDL_HideCursor() bool $foreign libsdl

pub fn hide_cursor() bool {
	return SDL_HideCursor()
}

fn SDL_SetWindowRelativeMouseMode(window &SDL_Window, enabled bool) bool $foreign libsdl

pub fn set_window_relative_mouse_mode(window &Window, enabled bool) bool {
	return SDL_SetWindowRelativeMouseMode(window, enabled)
}

fn SDL_GetRelativeMouseState(x &f32, y &f32) u32 $foreign libsdl

pub fn get_relative_mouse_state(x &f32, y &f32) u32 {
	return SDL_GetRelativeMouseState(x, y)
}

fn SDL_CreateSurfaceFrom(w int, h int, format u32, pixels &void, pitch int) &SDL_Surface $foreign libsdl

pub fn create_surface_from(w int, h int, format u32, pixels &void, pitch int) &Surface {
	return SDL_CreateSurfaceFrom(w, h, format, pixels, pitch)
}

fn SDL_CreateSurfacePalette(surface &SDL_Surface) &SDL_Palette $foreign libsdl

pub fn create_surface_palette(surface &Surface) &Palette {
	return SDL_CreateSurfacePalette(surface)
}

fn SDL_SetPaletteColors(palette &SDL_Palette, colors &SDL_Color, firstcolor int, ncolors int) bool $foreign libsdl

pub fn set_palette_colors(palette &Palette, colors &Color, firstcolor int, ncolors int) bool {
	return SDL_SetPaletteColors(palette, colors, firstcolor, ncolors)
}

fn SDL_SetSurfaceColorKey(surface &SDL_Surface, enabled bool, key u32) bool $foreign libsdl

pub fn set_surface_color_key(surface &Surface, enabled bool, key u32) bool {
	return SDL_SetSurfaceColorKey(surface, enabled, key)
}

fn SDL_CreateTextureFromSurface(ren &SDL_Renderer, surface &SDL_Surface) &SDL_Texture $foreign libsdl

pub fn create_texture_from_surface(ren &Renderer, surface &Surface) &Texture {
	return SDL_CreateTextureFromSurface(ren, surface)
}

fn SDL_CreateTexture(ren &SDL_Renderer, format u32, access int, w int, h int) &SDL_Texture $foreign libsdl

pub fn create_texture(ren &Renderer, format u32, access int, w int, h int) &Texture {
	return SDL_CreateTexture(ren, format, access, w, h)
}

fn SDL_UpdateTexture(texture &SDL_Texture, rect &SDL_Rect, pixels &void, pitch int) bool $foreign libsdl

pub fn update_texture(texture &Texture, rect &Rect, pixels &void, pitch int) bool {
	return SDL_UpdateTexture(texture, rect, pixels, pitch)
}

fn SDL_SetTextureScaleMode(texture &SDL_Texture, mode int) bool $foreign libsdl

pub fn set_texture_scale_mode(texture &Texture, mode int) bool {
	return SDL_SetTextureScaleMode(texture, mode)
}

fn SDL_RenderTexture(ren &SDL_Renderer, texture &SDL_Texture, srcrect &SDL_FRect, dstrect &SDL_FRect) bool $foreign libsdl

pub fn render_texture(ren &Renderer, texture &Texture, srcrect &FRect, dstrect &FRect) bool {
	return SDL_RenderTexture(ren, texture, srcrect, dstrect)
}

fn SDL_DestroySurface(surface &SDL_Surface) $foreign libsdl

pub fn destroy_surface(surface &Surface) {
	SDL_DestroySurface(surface)
}

fn SDL_DestroyTexture(texture &SDL_Texture) $foreign libsdl

pub fn destroy_texture(texture &Texture) {
	SDL_DestroyTexture(texture)
}

fn SDL_SetRenderVSync(renderer &SDL_Renderer, vsync int) bool $foreign libsdl

pub fn set_render_vsync(renderer &Renderer, vsync int) bool {
	return SDL_SetRenderVSync(renderer, vsync)
}

fn SDL_SetRenderDrawBlendMode(renderer &SDL_Renderer, mode u32) bool $foreign libsdl

pub fn set_render_draw_blend_mode(renderer &Renderer, mode u32) bool {
	return SDL_SetRenderDrawBlendMode(renderer, mode)
}

fn SDL_SetRenderClipRect(renderer &SDL_Renderer, rect &SDL_Rect) bool $foreign libsdl

pub fn set_render_clip_rect(renderer &Renderer, rect &Rect) bool {
	return SDL_SetRenderClipRect(renderer, rect)
}

fn SDL_RenderFillRect(renderer &SDL_Renderer, rect &SDL_FRect) bool $foreign libsdl

pub fn render_fill_rect(renderer &Renderer, rect &FRect) bool {
	return SDL_RenderFillRect(renderer, rect)
}

fn SDL_RenderLine(renderer &SDL_Renderer, x1 f32, y1 f32, x2 f32, y2 f32) bool $foreign libsdl

pub fn render_line(renderer &Renderer, x1 f32, y1 f32, x2 f32, y2 f32) bool {
	return SDL_RenderLine(renderer, x1, y1, x2, y2)
}

fn SDL_RenderDebugText(renderer &SDL_Renderer, x f32, y f32, str &char) bool $foreign libsdl

pub fn render_debug_text(renderer &Renderer, x f32, y f32, str &char) bool {
	return SDL_RenderDebugText(renderer, x, y, str)
}

fn SDL_RenderReadPixels(renderer &SDL_Renderer, rect &SDL_Rect) &SDL_Surface $foreign libsdl

pub fn render_read_pixels(renderer &Renderer, rect &Rect) &Surface {
	return SDL_RenderReadPixels(renderer, rect)
}

fn SDL_SaveBMP(surface &SDL_Surface, file &char) bool $foreign libsdl

pub fn save_bmp(surface &Surface, file &char) bool {
	return SDL_SaveBMP(surface, file)
}

fn SDL_OpenAudioDeviceStream(devid u32, spec &SDL_AudioSpec, cb &void, ud &void) &SDL_AudioStream $foreign libsdl

pub fn open_audio_device_stream(devid u32, spec &AudioSpec, cb &void, ud &void) &AudioStream {
	return SDL_OpenAudioDeviceStream(devid, spec, cb, ud)
}

fn SDL_PutAudioStreamData(stream &SDL_AudioStream, buf &void, len int) bool $foreign libsdl

pub fn put_audio_stream_data(stream &AudioStream, buf &void, len int) bool {
	return SDL_PutAudioStreamData(stream, buf, len)
}

fn SDL_ClearAudioStream(stream &SDL_AudioStream) bool $foreign libsdl

pub fn clear_audio_stream(stream &AudioStream) bool {
	return SDL_ClearAudioStream(stream)
}

fn SDL_GetAudioStreamQueued(stream &SDL_AudioStream) int $foreign libsdl

pub fn get_audio_stream_queued(stream &AudioStream) int {
	return SDL_GetAudioStreamQueued(stream)
}

fn SDL_ResumeAudioStreamDevice(stream &SDL_AudioStream) bool $foreign libsdl

pub fn resume_audio_stream_device(stream &AudioStream) bool {
	return SDL_ResumeAudioStreamDevice(stream)
}

fn SDL_DestroyAudioStream(stream &SDL_AudioStream) $foreign libsdl

pub fn destroy_audio_stream(stream &AudioStream) {
	SDL_DestroyAudioStream(stream)
}
