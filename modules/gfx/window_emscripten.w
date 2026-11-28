// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import os.input

libemwindow :: $system_library 'emscripten'

$c libemwindow {
	#include <stdlib.h>
	#include "@code.dir/window_emscripten_shim.h"
	$flag .c @code.dir/window_emscripten_shim.c
}

@[foreign: libemwindow]
struct WGfxEmEvent {
	type      int
	x         f32
	y         f32
	button    int
	num       int
	is_repeat int
	code      [32]u8
	path      &char
}

@[foreign: libemwindow]
struct WGfxEmDisplay {
	width         int
	height        int
	usable_x      int
	usable_y      int
	usable_width  int
	usable_height int
	scale         f32
}

fn w_gfx_em_window_open(width int, height int, title &char, pixel_width &int, pixel_height &int) int $foreign libemwindow
fn w_gfx_em_window_close() $foreign libemwindow
fn w_gfx_em_set_canvas_size(width int, height int) $foreign libemwindow
fn w_gfx_em_poll_event(event &WGfxEmEvent) int $foreign libemwindow
fn w_gfx_em_set_title(title &char) $foreign libemwindow
fn w_gfx_em_set_icon(width int, height int, pixels &u8) $foreign libemwindow
fn w_gfx_em_set_fullscreen(is_fullscreen int) $foreign libemwindow
fn w_gfx_em_is_fullscreen() int $foreign libemwindow
fn w_gfx_em_set_vsync(is_vsync int) $foreign libemwindow
fn w_gfx_em_canvas_x() int $foreign libemwindow
fn w_gfx_em_canvas_y() int $foreign libemwindow
fn w_gfx_em_display(display &WGfxEmDisplay) $foreign libemwindow
fn w_gfx_em_put_pixels(pixels &u8, width int, height int) $foreign libemwindow
fn w_gfx_em_free(ptr &void) $foreign libemwindow 'free'

// `WGfxEmEvent.type`s of `window_emscripten_shim.h`
c_em_resize :: 1
c_em_mouse_move :: 2
c_em_mouse_down :: 3
c_em_mouse_up :: 4
c_em_scroll :: 5
c_em_key_down :: 6
c_em_key_up :: 7
c_em_focus_in :: 8
c_em_focus_out :: 9
c_em_touch_down :: 10
c_em_touch_up :: 11
c_em_touch_move :: 12
c_em_drag_enter :: 13
c_em_drag_move :: 14
c_em_drag_leave :: 15
c_em_drop_file :: 16
c_em_drop_complete :: 17
c_em_display_changed :: 18

c_em_display_id :: u32(1) // the viewport of the page is the only display

// EmscriptenWindowState represents the canvas of the web page, the only window in a browser.
struct EmscriptenWindowState {
	events           &input.Input
	generation       u16 = 1
	is_open          bool
	image            Image
	width            int
	height           int
	is_vsync         bool
	drop_paths       []string // paths of the drop in progress, `drop_complete` gives them to the drop store
	readback_scratch []u8
	display_infos    []DisplayInfo
}

fn (c &Context) window_shutdown() {
	if c.window_state == nil {
		return
	}
	state := &EmscriptenWindowState(c.window_state)
	if state.is_open {
		c.em_close(state)
	}
	if state.readback_scratch.len > 0 {
		state.readback_scratch.free()
	}
	state.events.free()
	state.drop_paths.free()
	state.display_infos.free()
	c.allocator.free(state)
	c.window_state = nil
}

// em_state returns the window state.
fn (c &Context) em_state() !&EmscriptenWindowState {
	if c.window_state != nil {
		return &EmscriptenWindowState(c.window_state)
	}
	state := &EmscriptenWindowState{
		events:        input.new(event_queue_size: c_event_queue_capacity, allocator: c.allocator)!
		drop_paths:    []string{@allocator: c.allocator}
		display_infos: []DisplayInfo{len: 1, @allocator: c.allocator}
		@allocator:    c.allocator
	}
	c.window_state = state
	return state
}

// make_window returns the canvas of the web page, `Module.canvas`, the page element with id `w_gfx_canvas` or a new
// canvas. A canvas the page has not sized with CSS gets `desc.width` x `desc.height` CSS pixels, at most the viewport
// below the top of the canvas. The window size
// is in pixels, `devicePixelRatio` pixels per CSS pixel, and follows the CSS size of the canvas with `resize` events.
// NOTE: a page has only one window, browsers show `requestAnimationFrame` frames of `run`, see `run`
pub fn (c &Context) make_window(desc WindowDesc) !Window {
	if !c.valid {
		return error('gfx: make_window called on an invalid context'@error)
	}
	check_window_icons(desc.icons)!
	state := c.em_state()!
	if state.is_open {
		return error('gfx: a web page has only one window, its canvas'@error)
	}
	title := desc.title.clone(c.allocator)
	pixel_width := 0
	pixel_height := 0
	is_opened :: w_gfx_em_window_open(desc.width, desc.height, &char(title.str), &pixel_width, &pixel_height) != 0
	c.allocator.free(title.str)
	if !is_opened {
		return error('gfx: there is no web page for the canvas'@error)
	}
	state.image = c.make_image(width: pixel_width, height: pixel_height, sample_count: desc.sample_count) or {
		w_gfx_em_window_close()
		return err
	}
	state.width = pixel_width
	state.height = pixel_height
	state.is_open = true
	state.is_vsync = desc.is_vsync
	if !desc.is_vsync {
		w_gfx_em_set_vsync(0)
	}
	window :: state.window()
	if desc.icons.len > 0 {
		c.set_window_icon(window, desc.icons) or {}
	}
	if desc.is_fullscreen {
		w_gfx_em_set_fullscreen(1)
	}
	// size is known before first frame
	state.push_window_event(.resize, f32(state.width), f32(state.height), .mouse_none, .key_none, 0)
	return window
}

fn (s &EmscriptenWindowState) window() Window {
	return Window{
		id: (u32(s.generation) << u32(16)) | u32(1)
	}
}

fn (c &Context) em_close(state &EmscriptenWindowState) {
	w_gfx_em_window_close()
	if state.image.id != u32(0) {
		c.destroy_image(state.image)
		state.image = Image{}
	}
	for path in state.drop_paths {
		c.allocator.free(path.str)
	}
	state.drop_paths.clear()
	state.is_open = false
	state.generation++
	if state.generation == u16(0) {
		state.generation = u16(1)
	}
}

// close_window stops the events of the canvas and destroys the render target of `window`.
// NOTE: Stale handles are ignored
pub fn (c &Context) close_window(window Window) {
	c.em_check_window(window) or { return }
	state := &EmscriptenWindowState(c.window_state)
	c.em_close(state)
	state.events.drop_window(window.id)
}

fn (c &Context) em_check_window(window Window) ! {
	if c.window_state == nil {
		return error('gfx: no window is open'@error)
	}
	state :: &EmscriptenWindowState(c.window_state)
	if !state.is_open || state.window().id != window.id {
		return error('gfx: stale window handle'@error)
	}
}

// em_pump handles all pending events of the canvas.
fn (c &Context) em_pump(state &EmscriptenWindowState) {
	raw := WGfxEmEvent{}
	for w_gfx_em_poll_event(&raw) != 0 {
		c.em_handle_event(state, &raw)
	}
}

// em_handle_event queues the `input.Event`s of canvas event `raw`.
fn (c &Context) em_handle_event(state &EmscriptenWindowState, raw &WGfxEmEvent) {
	match raw.type {
		c_em_resize {
			c.em_resize(state, int(raw.x), int(raw.y))
		}
		c_em_mouse_move {
			state.push_window_event(.mouse_move, raw.x, raw.y, .mouse_none, .key_none, 0)
		}
		c_em_mouse_down, c_em_mouse_up {
			event_type :: if raw.type == c_em_mouse_down { input.EventType.mouse_down } else { .mouse_up }
			button :: if raw.button >= 1 && raw.button <= 5 { input.MouseButton(raw.button) } else { .mouse_none }
			state.push_window_event(event_type, raw.x, raw.y, button, .key_none, 0)
		}
		c_em_scroll {
			state.push_window_event(.scroll, raw.x, raw.y, .mouse_none, .key_none, 0)
		}
		c_em_key_down, c_em_key_up {
			key :: input.key_from_dom_code(em_event_code(raw))
			if key == .key_none || !state.is_open {
				return
			}
			event_type :: if raw.type == c_em_key_down { input.EventType.key_down } else { .key_up }
			state.events.push(input.Event{
				type:      event_type
				window:    state.window().id
				key:       key
				is_repeat: event_type == .key_down && raw.is_repeat != 0
			})
		}
		c_em_focus_in {
			state.push_window_event(.focus_in, 0.0, 0.0, .mouse_none, .key_none, 0)
		}
		c_em_focus_out {
			state.push_window_event(.focus_out, 0.0, 0.0, .mouse_none, .key_none, 0)
		}
		c_em_touch_down {
			state.push_window_event(.touch_down, raw.x, raw.y, .mouse_none, .key_none, raw.num)
		}
		c_em_touch_up {
			state.push_window_event(.touch_up, raw.x, raw.y, .mouse_none, .key_none, raw.num)
		}
		c_em_touch_move {
			state.push_window_event(.touch_move, raw.x, raw.y, .mouse_none, .key_none, raw.num)
		}
		c_em_drag_enter {
			state.push_window_event(.drag_enter, raw.x, raw.y, .mouse_none, .key_none, 0)
		}
		c_em_drag_move {
			state.push_window_event(.drag_move, raw.x, raw.y, .mouse_none, .key_none, 0)
		}
		c_em_drag_leave {
			state.push_window_event(.drag_leave, 0.0, 0.0, .mouse_none, .key_none, 0)
		}
		c_em_drop_file {
			if raw.path != nil {
				state.drop_paths << unsafe_cstring(raw.path).clone(c.allocator)
				w_gfx_em_free(raw.path)
			}
		}
		c_em_drop_complete {
			if state.is_open {
				c.queue_drop(state.events, state.window().id, raw.x, raw.y, state.drop_paths)
			} else {
				for path in state.drop_paths {
					c.allocator.free(path.str)
				}
			}
			state.drop_paths.clear()
		}
		c_em_display_changed {
			state.events.push(input.Event{
				type: .display_changed
				num:  int(c_em_display_id)
			})
		}
		else {}
	}
}

// em_event_code returns `KeyboardEvent.code` of key event `raw`.
// NOTE: the returned string is a view of `raw`, do not free it
fn em_event_code(raw &WGfxEmEvent) string {
	code_len := 0
	for code_len < raw.code.len && raw.code[code_len] != u8(0) {
		code_len++
	}
	return string{
		str: &raw.code[0]
		len: u32(code_len)
	}
}

// unsafe_cstring returns a view of the NUL terminated C string `ptr`.
// NOTE: do not free the returned string
fn unsafe_cstring(ptr &char) string {
	bytes :: &u8(ptr)
	byte_count := 0
	for bytes[byte_count] != u8(0) {
		byte_count++
	}
	return string{
		str: bytes
		len: u32(byte_count)
	}
}

// em_resize resizes the render target and the canvas to `new_width` x `new_height` pixels and queues a `resize`
// event if the size changed.
fn (c &Context) em_resize(state &EmscriptenWindowState, new_width int, new_height int) {
	if !state.is_open || new_width <= 0 || new_height <= 0 || (new_width == state.width && new_height == state.height) {
		return
	}
	image_slot := c.image_slot(state.image) or { return }
	c.backend_discard_image(image_slot)
	image_slot.desc.width = new_width
	image_slot.desc.height = new_height
	c.backend_make_image(image_slot) or { return }
	w_gfx_em_set_canvas_size(new_width, new_height)
	state.width = new_width
	state.height = new_height
	state.push_window_event(.resize, f32(new_width), f32(new_height), .mouse_none, .key_none, 0)
}

fn (s &EmscriptenWindowState) push_window_event(event_type input.EventType, x f32, y f32, button input.MouseButton, key input.Key, touch_id int) {
	if !s.is_open {
		return
	}
	s.events.push(input.Event{
		type:   event_type
		window: s.window().id
		x:      x
		y:      y
		button: button
		key:    key
		num:    touch_id
	})
}

// window_image returns the render target of `window`. Call `begin_pass`, draw, `present` on it...
pub fn (c &Context) window_image(window Window) !Image {
	c.em_check_window(window)!
	return (&EmscriptenWindowState(c.window_state)).image
}

// window_should_close returns `true` for a stale handle. The browser closes a web page without asking the program.
pub fn (c &Context) window_should_close(window Window) bool {
	c.em_check_window(window) or { return true }
	return false
}

// present shows the rendered image of `window` on the canvas, the browser shows it after the frame of `run`.
pub fn (c &Context) present(window Window) ! {
	c.em_check_window(window)!
	state := &EmscriptenWindowState(c.window_state)
	c.em_pump(state)
	image_slot :: c.image_slot(state.image)!
	$if !@d.gfx_backend || @d.gfx_backend == 'gl' {
		gl :: c.gl_state()
		// render target and default framebuffer are bottom-up
		framebuffer :: image_slot.gl_framebuffer
		gl_bind_framebuffer(c_gl_read_framebuffer, framebuffer)
		gl_bind_framebuffer(c_gl_draw_framebuffer, 0)
		gl_blit_framebuffer(0, 0, state.width, state.height, 0, 0, state.width, state.height, c_gl_color_buffer_bit, u32(c_gl_nearest))
		gl_bind_framebuffer(c_gl_framebuffer, 0)
		if egl_swap_buffers(gl.platform.egl_display, gl.platform.egl_surface) == u32(0) {
			return error('gfx: the WebGL context of the canvas is lost (egl error ${egl_get_error()})'@error)
		}
	} $else {
		if image_slot.pixels == nil {
			c.window_grow_scratch(&state.readback_scratch, state.width * state.height * 4)
		}
		rgba_pixels :: c.window_present_pixels(state.image, state.readback_scratch)!
		w_gfx_em_put_pixels(rgba_pixels, state.width, state.height)
	}
}

// set_vsync makes `run` call `frame` once per animation frame of the browser, or as fast as possible.
pub fn (c &Context) set_vsync(window Window, is_vsync bool) ! {
	c.em_check_window(window)!
	state := &EmscriptenWindowState(c.window_state)
	state.is_vsync = is_vsync
	w_gfx_em_set_vsync(if is_vsync { 1 } else { 0 })
}

// is_vsync returns `true` if `window` paces `present` to the display, or `false` for a stale handle.
pub fn (c &Context) is_vsync(window Window) bool {
	c.em_check_window(window) or { return false }
	return (&EmscriptenWindowState(c.window_state)).is_vsync
}

pub fn (c &Context) start_window_move(window Window) ! {
	return error('gfx: a web page canvas can not be moved'@error)
}

pub fn (c &Context) start_window_resize(window Window, edge ResizeEdge) ! {
	return error('gfx: a web page canvas is resized by the page'@error)
}

pub fn (c &Context) set_window_decorated(window Window, is_decorated bool) ! {
	return error('gfx: a web page canvas has no decorations'@error)
}

pub fn (c &Context) is_window_decorated(window Window) bool {
	return false
}

// set_window_title sets the title of the web page.
pub fn (c &Context) set_window_title(window Window, title string) ! {
	c.em_check_window(window)!
	title_c := title.clone(c.allocator)
	w_gfx_em_set_title(&char(title_c.str))
	c.allocator.free(title_c.str)
}

// set_window_icon makes the largest of `icons` the icon of the web page.
pub fn (c &Context) set_window_icon(window Window, icons []WindowIcon) ! {
	c.em_check_window(window)!
	check_window_icons(icons)!
	largest :: largest_window_icon(icons)
	if largest < 0 {
		return
	}
	icon :: icons[largest]
	w_gfx_em_set_icon(icon.width, icon.height, &u8(icon.pixels.data))
}

// set_window_fullscreen shows the canvas on the whole screen, or ends it. A `resize` event follows.
// NOTE: browsers allow it for a few seconds after a click or key press on the page
pub fn (c &Context) set_window_fullscreen(window Window, is_fullscreen bool) ! {
	c.em_check_window(window)!
	w_gfx_em_set_fullscreen(if is_fullscreen { 1 } else { 0 })
}

// is_window_fullscreen returns `true` if the canvas is on the whole screen.
pub fn (c &Context) is_window_fullscreen(window Window) bool {
	c.em_check_window(window) or { return false }
	return w_gfx_em_is_fullscreen() != 0
}

// window_events returns the event queue of `window`.
fn (c &Context) window_events(window Window) !&input.Input {
	c.em_check_window(window)!
	return (&EmscriptenWindowState(c.window_state)).events
}

pub fn (c &Context) set_window_pos(window Window, x int, y int) ! {
	return error('gfx: a web page canvas can not be moved'@error)
}

// window_x returns the x position of the canvas in the browser window in CSS pixels, or `0` for a stale handle.
pub fn (c &Context) window_x(window Window) int {
	c.em_check_window(window) or { return 0 }
	return w_gfx_em_canvas_x()
}

// window_y returns the y position of the canvas in the browser window in CSS pixels, or `0` for a stale handle.
pub fn (c &Context) window_y(window Window) int {
	c.em_check_window(window) or { return 0 }
	return w_gfx_em_canvas_y()
}

// window_width returns the width of `window` in pixels, or `0` for a stale handle.
pub fn (c &Context) window_width(window Window) int {
	c.em_check_window(window) or { return 0 }
	return (&EmscriptenWindowState(c.window_state)).width
}

// window_height returns the height of `window` in pixels, or `0` for a stale handle.
pub fn (c &Context) window_height(window Window) int {
	c.em_check_window(window) or { return 0 }
	return (&EmscriptenWindowState(c.window_state)).height
}

// display_infos returns the viewport of the page as the only display.
fn (c &Context) display_infos() []DisplayInfo {
	state := c.em_state() or { return []DisplayInfo{} }
	screen := WGfxEmDisplay{}
	w_gfx_em_display(&screen)
	info := DisplayInfo{
		display:       Display{
			id: c_em_display_id
		}
		bounds:        Rect{
			w: screen.width
			h: screen.height
		}
		usable_bounds: Rect{
			x: screen.usable_x
			y: screen.usable_y
			w: screen.usable_width
			h: screen.usable_height
		}
		pixel_width:   int(f32(screen.width) * screen.scale + 0.5)
		pixel_height:  int(f32(screen.height) * screen.scale + 0.5)
		scale:         screen.scale
		is_primary:    true
	}
	name :: 'BROWSER'
	info.set_name(name.str, int(name.len))
	state.display_infos[0] = info
	return state.display_infos
}

pub fn (c &Context) pointer_display() Display {
	return c.primary_display()
}

pub fn (c &Context) window_display(window Window) Display {
	return c.primary_display()
}

// poll_event pops the next pending event into `event`, handling the events of the canvas first.
// poll_event returns `false` if no event is pending.
pub fn (c &Context) poll_event(event &input.Event) bool {
	state := c.em_state() or { return false }
	c.em_pump(state)
	return c.window_poll(state.events, event)
}
