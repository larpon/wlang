// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Header decls for `window_emscripten_shim.c`

#ifndef W_GFX_WINDOW_EMSCRIPTEN_SHIM_H
#define W_GFX_WINDOW_EMSCRIPTEN_SHIM_H

#include <stdint.h>

#define W_GFX_EM_RESIZE 1
#define W_GFX_EM_MOUSE_MOVE 2
#define W_GFX_EM_MOUSE_DOWN 3
#define W_GFX_EM_MOUSE_UP 4
#define W_GFX_EM_SCROLL 5
#define W_GFX_EM_KEY_DOWN 6
#define W_GFX_EM_KEY_UP 7
#define W_GFX_EM_FOCUS_IN 8
#define W_GFX_EM_FOCUS_OUT 9
#define W_GFX_EM_TOUCH_DOWN 10
#define W_GFX_EM_TOUCH_UP 11
#define W_GFX_EM_TOUCH_MOVE 12
#define W_GFX_EM_DRAG_ENTER 13
#define W_GFX_EM_DRAG_MOVE 14
#define W_GFX_EM_DRAG_LEAVE 15
#define W_GFX_EM_DROP_FILE 16
#define W_GFX_EM_DROP_COMPLETE 17
#define W_GFX_EM_DISPLAY_CHANGED 18

// WGfxEmEvent is one event of the canvas. `path` of a `W_GFX_EM_DROP_FILE` is `malloc`ed, the receiver frees it.
struct WGfxEmEvent {
	int32_t type;
	float x; // canvas pixels, the size of a `W_GFX_EM_RESIZE` and steps of a `W_GFX_EM_SCROLL`
	float y;
	int32_t button; // `input.MouseButton` of mouse buttons
	int32_t num; // touch point id, dropped file count
	int32_t is_repeat;
	char code[32]; // `KeyboardEvent.code` of keys
	char *path;
};

// WGfxEmDisplay is the viewport of the page, sizes are CSS pixels.
struct WGfxEmDisplay {
	int32_t width;
	int32_t height;
	int32_t usable_x;
	int32_t usable_y;
	int32_t usable_width;
	int32_t usable_height;
	float scale; // `devicePixelRatio`
};

int32_t w_gfx_em_canvas_init(void);
int32_t w_gfx_em_window_open(int32_t width, int32_t height, const char *title, int32_t *pixel_width, int32_t *pixel_height);
void w_gfx_em_window_close(void);
void w_gfx_em_set_canvas_size(int32_t width, int32_t height);
int32_t w_gfx_em_poll_event(struct WGfxEmEvent *event);
void w_gfx_em_set_title(const char *title);
void w_gfx_em_set_icon(int32_t width, int32_t height, const uint8_t *pixels);
void w_gfx_em_set_fullscreen(int32_t is_fullscreen);
int32_t w_gfx_em_is_fullscreen(void);
void w_gfx_em_set_vsync(int32_t is_vsync);
int32_t w_gfx_em_canvas_x(void);
int32_t w_gfx_em_canvas_y(void);
void w_gfx_em_display(struct WGfxEmDisplay *display);
void w_gfx_em_put_pixels(const uint8_t *pixels, int32_t width, int32_t height);

#endif
