// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import android
$import mem
$import android.config
$import os.input

libandroid_window :: $system_library 'libandroid'
$c libandroid_window {
	#include <android/native_window.h>
	#include <android/input.h>
	$flag .ld -landroid
}

@[foreign: libandroid_window; typedef]
struct ANativeWindow_Buffer {
	width  i32
	height i32
	stride i32 // pixels per row
	format i32
	bits   &void
}

fn ANativeWindow_getWidth(window &void) i32 $foreign libandroid_window
fn ANativeWindow_getHeight(window &void) i32 $foreign libandroid_window
fn ANativeWindow_setBuffersGeometry(window &void, width i32, height i32, format i32) i32 $foreign libandroid_window
fn ANativeWindow_lock(window &void, buffer &ANativeWindow_Buffer, dirty_bounds &void) i32 $foreign libandroid_window
fn ANativeWindow_unlockAndPost(window &void) i32 $foreign libandroid_window
fn AInputEvent_getType(event &void) i32 $foreign libandroid_window
fn AKeyEvent_getAction(event &void) i32 $foreign libandroid_window
fn AKeyEvent_getKeyCode(event &void) i32 $foreign libandroid_window
fn AKeyEvent_getRepeatCount(event &void) i32 $foreign libandroid_window
fn AMotionEvent_getAction(event &void) i32 $foreign libandroid_window
fn AMotionEvent_getButtonState(event &void) i32 $foreign libandroid_window
fn AMotionEvent_getPointerCount(event &void) usize $foreign libandroid_window
fn AMotionEvent_getPointerId(event &void, pointer_index usize) i32 $foreign libandroid_window
fn AMotionEvent_getToolType(event &void, pointer_index usize) i32 $foreign libandroid_window
fn AMotionEvent_getX(event &void, pointer_index usize) f32 $foreign libandroid_window
fn AMotionEvent_getY(event &void, pointer_index usize) f32 $foreign libandroid_window
fn AMotionEvent_getAxisValue(event &void, axis i32, pointer_index usize) f32 $foreign libandroid_window

c_android_format_rgba8 :: 1 // WINDOW_FORMAT_RGBA_8888
c_android_input_key :: 1 // AINPUT_EVENT_TYPE_KEY
c_android_input_motion :: 2 // AINPUT_EVENT_TYPE_MOTION
c_android_key_down :: 0 // AKEY_EVENT_ACTION_DOWN
c_android_key_up :: 1 // AKEY_EVENT_ACTION_UP
c_android_motion_action_mask :: 0xff // AMOTION_EVENT_ACTION_MASK
c_android_motion_pointer_shift :: 8 // AMOTION_EVENT_ACTION_POINTER_INDEX_SHIFT
c_android_motion_down :: 0 // AMOTION_EVENT_ACTION_DOWN
c_android_motion_up :: 1 // AMOTION_EVENT_ACTION_UP
c_android_motion_move :: 2 // AMOTION_EVENT_ACTION_MOVE
c_android_motion_cancel :: 3 // AMOTION_EVENT_ACTION_CANCEL
c_android_motion_pointer_down :: 5 // AMOTION_EVENT_ACTION_POINTER_DOWN
c_android_motion_pointer_up :: 6 // AMOTION_EVENT_ACTION_POINTER_UP
c_android_motion_hover_move :: 7 // AMOTION_EVENT_ACTION_HOVER_MOVE
c_android_motion_scroll :: 8 // AMOTION_EVENT_ACTION_SCROLL
c_android_tool_mouse :: 3 // AMOTION_EVENT_TOOL_TYPE_MOUSE
c_android_button_primary :: 1 // AMOTION_EVENT_BUTTON_PRIMARY
c_android_button_secondary :: 2 // AMOTION_EVENT_BUTTON_SECONDARY
c_android_button_tertiary :: 4 // AMOTION_EVENT_BUTTON_TERTIARY
c_android_axis_vscroll :: 9 // AMOTION_EVENT_AXIS_VSCROLL
c_android_axis_hscroll :: 10 // AMOTION_EVENT_AXIS_HSCROLL
c_android_absent_window_wait_ms :: 100 // `present` wait for activity events while there is no native window

// AndroidWindowState represents one Activity window.
// NOTE: `ANativeWindow` comes and goes with `window_created` and `window_destroyed` events but render target `image` stays
struct AndroidWindowState {
	events              &input.Input
	generation          u16 = 1
	is_open             bool
	image               Image
	width               int
	height              int
	native_window       &void // `nil` while Java/Android activity has no window
	egl_surface         &void
	is_vsync            bool
	is_fullscreen       bool
	is_back_key_handled bool // a Back key press is not passed on to the system, which would close the activity
	should_close        bool
	button_state        i32
	readback_scratch    []u8
	display_infos       []DisplayInfo // actual screen
}

fn (c &Context) window_shutdown() {
	if c.window_state == nil {
		return
	}
	state := &AndroidWindowState(c.window_state)
	if state.is_open {
		c.android_close(state)
	}
	if state.readback_scratch.len > 0 {
		state.readback_scratch.free()
	}
	state.events.free()
	state.display_infos.free()
	c.allocator.free(state)
	c.window_state = nil
}

// android_state returns the window state.
fn (c &Context) android_state() !&AndroidWindowState {
	if c.window_state != nil {
		return &AndroidWindowState(c.window_state)
	}
	state := &AndroidWindowState{
		events:        input.new(event_queue_size: c_event_queue_capacity, allocator: c.allocator)!
		display_infos: []DisplayInfo{len: 1, @allocator: c.allocator}
		@allocator:    c.allocator
	}
	c.window_state = state
	return state
}

// make_window returns the activity window.
// make_window waits for the activity to get a native window handle and queues a `resize` event,
// NOTE: the queued event is not necessarily `desc.width` x `desc.height`
// Currently, in W, Android apps has/is only one window
pub fn (c &Context) make_window(desc WindowDesc) !Window {
	if !c.valid {
		return error('gfx: make_window called on an invalid context'@error)
	}
	check_window_icons(desc.icons)!
	state := c.android_state()!
	if state.is_open {
		return error('gfx: Android activity has only one window'@error)
	}
	if desc.is_fullscreen {
		android.set_fullscreen(true)!
		state.is_fullscreen = true
	}
	state.is_back_key_handled = desc.is_back_key_handled
	app_event := android.Event{}
	for android.window() == nil {
		if android.is_destroy_requested() {
			return error('gfx: activity destroyed'@error)
		}
		if android.wait_event(&app_event, -1) {
			c.android_handle_app_event(state, app_event)
		}
		c.android_pump(state)
	}
	native_window :: android.window()
	state.width = int(ANativeWindow_getWidth(native_window))
	state.height = int(ANativeWindow_getHeight(native_window))
	if state.width <= 0 || state.height <= 0 {
		return error('gfx: the native window has no size'@error)
	}
	state.image = c.make_image(width: state.width, height: state.height, sample_count: desc.sample_count)!
	state.is_vsync = desc.is_vsync
	state.should_close = false
	state.is_open = true
	c.android_attach_surface(state) or {
		c.android_close(state)
		return err
	}

	// size is known before first frame
	state.push_window_event(.resize, f32(state.width), f32(state.height), .mouse_none, .key_none, 0)
	return state.window()
}

fn (s &AndroidWindowState) window() Window {
	return Window{
		id: (u32(s.generation) << u32(16)) | u32(1)
	}
}

fn (c &Context) android_close(state &AndroidWindowState) {
	c.android_detach_surface(state)
	if state.image.id != u32(0) {
		c.destroy_image(state.image)
		state.image = Image{}
	}
	state.is_open = false
	state.generation++
	if state.generation == u16(0) {
		state.generation = u16(1)
	}
}

// close_window destroys the render target of `window`.
// NOTE: Stale handles are ignored
pub fn (c &Context) close_window(window Window) {
	c.android_check_window(window) or { return }
	state := &AndroidWindowState(c.window_state)
	c.android_close(state)
	state.events.drop_window(window.id)
}

fn (c &Context) android_check_window(window Window) ! {
	if c.window_state == nil {
		return error('gfx: no window is open'@error)
	}
	state :: &AndroidWindowState(c.window_state)
	if !state.is_open || state.window().id != window.id {
		return error('gfx: stale window handle'@error)
	}
}

// android_attach_surface makes a presentable surface of the current native window (if one is there and ready).
fn (c &Context) android_attach_surface(state &AndroidWindowState) ! {
	native_window :: android.window()
	if native_window == nil || native_window == state.native_window {
		return
	}
	c.android_detach_surface(state)
	$if !@d.gfx_backend || @d.gfx_backend == 'gl' {
		gl :: c.gl_state()
		visual_id := 0
		egl_get_config_attrib(gl.platform.egl_display, gl.platform.egl_config, c_egl_native_visual_id, &visual_id)
		ANativeWindow_setBuffersGeometry(native_window, 0, 0, i32(visual_id))
		surface :: egl_create_window_surface(gl.platform.egl_display, gl.platform.egl_config, native_window, nil)
		if surface == nil {
			return error('gfx: eglCreateWindowSurface failed (egl error ${egl_get_error()})'@error)
		}
		if egl_make_current(gl.platform.egl_display, surface, surface, gl.platform.egl_context) == u32(0) {
			egl_destroy_surface(gl.platform.egl_display, surface)
			return error('gfx: eglMakeCurrent of the window surface failed (egl error ${egl_get_error()})'@error)
		}
		egl_swap_interval(gl.platform.egl_display, if state.is_vsync { 1 } else { 0 })
		state.egl_surface = surface
	} $else {
		ANativeWindow_setBuffersGeometry(native_window, 0, 0, c_android_format_rgba8)
	}
	state.native_window = native_window
	c.android_check_size(state)
}

// android_detach_surface frees the surface of the native window.
// NOTE: after a call to android_detach_surface the window can be released
fn (c &Context) android_detach_surface(state &AndroidWindowState) {
	$if !@d.gfx_backend || @d.gfx_backend == 'gl' {
		if state.egl_surface != nil {
			gl :: c.gl_state()
			egl_make_current(gl.platform.egl_display, gl.platform.egl_surface, gl.platform.egl_surface, gl.platform.egl_context)
			egl_destroy_surface(gl.platform.egl_display, state.egl_surface)
			state.egl_surface = nil
		}
	}
	state.native_window = nil
}

// android_check_size resizes render target to native window size and queues a `resize` event if it changed.
fn (c &Context) android_check_size(state &AndroidWindowState) {
	if !state.is_open || state.native_window == nil {
		return
	}
	new_width :: int(ANativeWindow_getWidth(state.native_window))
	new_height :: int(ANativeWindow_getHeight(state.native_window))
	if new_width <= 0 || new_height <= 0 || (new_width == state.width && new_height == state.height) {
		return
	}
	image_slot := c.image_slot(state.image) or { return }
	c.backend_discard_image(image_slot)
	image_slot.desc.width = new_width
	image_slot.desc.height = new_height
	c.backend_make_image(image_slot) or { return }
	state.width = new_width
	state.height = new_height
	state.push_window_event(.resize, f32(new_width), f32(new_height), .mouse_none, .key_none, 0)
}

fn (c &Context) android_handle_app_event(state &AndroidWindowState, app_event android.Event) {
	match app_event.kind {
		.window_created {
			if state.is_open {
				c.android_attach_surface(state) or { eprintln(err.msg()) }
			}
		}
		.window_resized, .window_redraw_needed, .config_changed, .content_rect_changed {
			c.android_check_size(state)
		}
		.window_destroyed {
			c.android_detach_surface(state)
			android.release_window()
		}
		.focus_gained {
			state.push_window_event(.focus_in, 0.0, 0.0, .mouse_none, .key_none, 0)
		}
		.focus_lost {
			state.push_window_event(.focus_out, 0.0, 0.0, .mouse_none, .key_none, 0)
		}
		.destroy {
			state.should_close = true
			state.push_window_event(.window_close, 0.0, 0.0, .mouse_none, .key_none, 0)
		}
		else {}
	}
}

// android_pump handles all pending activity and input events.
fn (c &Context) android_pump(state &AndroidWindowState) {
	app_event := android.Event{}
	for android.poll_event(&app_event) {
		c.android_handle_app_event(state, app_event)
	}
	for {
		input_event :: android.next_input_event()
		if input_event == nil {
			break
		}
		android.finish_input_event(input_event, state.handle_input_event(input_event))
	}
}

// handle_input_event queues `input.Event`s of `AInputEvent` `input_event`.
// handle returns `true` if the event was handled/used.
fn (s &AndroidWindowState) handle_input_event(input_event &void) bool {
	event_type :: AInputEvent_getType(input_event)
	if event_type == c_android_input_key {
		key :: input.key_from_android_keycode(int(AKeyEvent_getKeyCode(input_event)))
		action :: AKeyEvent_getAction(input_event)
		if key == .key_none || (action != c_android_key_down && action != c_android_key_up) {
			return false
		}
		key_event_type :: if action == c_android_key_down { input.EventType.key_down } else { .key_up }
		s.events.push(input.Event{
			type:      key_event_type
			window:    s.window().id
			key:       key
			is_repeat: key_event_type == .key_down && AKeyEvent_getRepeatCount(input_event) > 0
		})
		if key == .key_back {
			// an unhandled Back key press gets the default handling of the system, which closes the activity
			return s.is_back_key_handled
		}
		return true
	}
	if event_type != c_android_input_motion {
		return false
	}
	full_action :: AMotionEvent_getAction(input_event)
	action :: full_action & c_android_motion_action_mask
	pointer_index :: usize(full_action >> c_android_motion_pointer_shift)
	if AMotionEvent_getToolType(input_event, 0) == c_android_tool_mouse {
		s.handle_mouse_event(input_event, action)
		return true
	}
	if action == c_android_motion_down || action == c_android_motion_pointer_down {
		s.push_touch(.touch_down, input_event, pointer_index)
	} else if action == c_android_motion_up || action == c_android_motion_pointer_up {
		s.push_touch(.touch_up, input_event, pointer_index)
	} else if action == c_android_motion_move {
		for i := usize(0); i < AMotionEvent_getPointerCount(input_event); i++ {
			s.push_touch(.touch_move, input_event, i)
		}
	} else if action == c_android_motion_cancel {
		for i := usize(0); i < AMotionEvent_getPointerCount(input_event); i++ {
			s.push_touch(.touch_up, input_event, i)
		}
	}
	return true
}

fn (s &AndroidWindowState) push_touch(event_type input.EventType, input_event &void, pointer_index usize) {
	x :: AMotionEvent_getX(input_event, pointer_index)
	y :: AMotionEvent_getY(input_event, pointer_index)
	touch_id :: int(AMotionEvent_getPointerId(input_event, pointer_index))
	s.push_window_event(event_type, x, y, .mouse_none, .key_none, touch_id)
}

fn (s &AndroidWindowState) handle_mouse_event(input_event &void, action i32) {
	x :: AMotionEvent_getX(input_event, 0)
	y :: AMotionEvent_getY(input_event, 0)
	if action == c_android_motion_scroll {
		scroll_x :: AMotionEvent_getAxisValue(input_event, c_android_axis_hscroll, 0)
		scroll_y :: AMotionEvent_getAxisValue(input_event, c_android_axis_vscroll, 0)
		s.push_window_event(.scroll, scroll_x, scroll_y, .mouse_none, .key_none, 0)
		return
	}
	if action == c_android_motion_move || action == c_android_motion_hover_move {
		s.push_window_event(.mouse_move, x, y, .mouse_none, .key_none, 0)
		return
	}
	if action != c_android_motion_down && action != c_android_motion_up {
		return
	}
	new_state :: AMotionEvent_getButtonState(input_event)
	changed :: new_state ^ s.button_state
	s.button_state = new_state
	button := input.MouseButton.mouse_left
	if changed & c_android_button_secondary != 0 {
		button = .mouse_right
	} else if changed & c_android_button_tertiary != 0 {
		button = .mouse_middle
	}
	event_type :: if action == c_android_motion_down { input.EventType.mouse_down } else { .mouse_up }
	s.push_window_event(event_type, x, y, button, .key_none, 0)
}

fn (s &AndroidWindowState) push_window_event(event_type input.EventType, x f32, y f32, button input.MouseButton, key input.Key, touch_id int) {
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
	c.android_check_window(window)!
	return (&AndroidWindowState(c.window_state)).image
}

// window_should_close returns `true` after the activity is destroyed.
pub fn (c &Context) window_should_close(window Window) bool {
	c.android_check_window(window) or { return true }
	return (&AndroidWindowState(c.window_state)).should_close
}

// present shows the rendered image of `window`.
// NOTE: if there is currently no native window (i.e. the activity is paused) present will wait, briefly, for activity events instead
pub fn (c &Context) present(window Window) ! {
	c.android_check_window(window)!
	state := &AndroidWindowState(c.window_state)
	c.android_pump(state)
	if state.native_window == nil {
		app_event := android.Event{}
		if android.wait_event(&app_event, c_android_absent_window_wait_ms) {
			c.android_handle_app_event(state, app_event)
		}
		return
	}
	image_slot :: c.image_slot(state.image)!
	$if !@d.gfx_backend || @d.gfx_backend == 'gl' {
		gl :: c.gl_state()
		// render target and default framebuffer are bottom-up
		framebuffer :: image_slot.gl_framebuffer
		gl_bind_framebuffer(c_gl_read_framebuffer, framebuffer)
		gl_bind_framebuffer(c_gl_draw_framebuffer, 0)
		gl_blit_framebuffer(0, 0, state.width, state.height, 0, 0, state.width, state.height, c_gl_color_buffer_bit, u32(c_gl_nearest))
		gl_bind_framebuffer(c_gl_framebuffer, 0)
		if egl_swap_buffers(gl.platform.egl_display, state.egl_surface) == u32(0) {
			return error('gfx: eglSwapBuffers failed (egl error ${egl_get_error()})'@error)
		}
	} $else {
		if image_slot.pixels == nil {
			c.window_grow_scratch(&state.readback_scratch, state.width * state.height * 4)
		}
		rgba_pixels :: c.window_present_pixels(state.image, state.readback_scratch)!
		buffer := ANativeWindow_Buffer{}
		if ANativeWindow_lock(state.native_window, &buffer, nil) != 0 {
			return error('gfx: ANativeWindow_lock failed'@error)
		}
		row_bytes :: (if int(buffer.width) < state.width { int(buffer.width) } else { state.width }) * 4
		row_count :: if int(buffer.height) < state.height { int(buffer.height) } else { state.height }
		for row := 0; row < row_count; row++ {
			mem.memcpy(&u8(buffer.bits) + (row * int(buffer.stride) * 4), rgba_pixels + (row * state.width * 4), isize(row_bytes))
		}
		ANativeWindow_unlockAndPost(state.native_window)
	}
}

// set_vsync turns pacing of `present` to the display on or off.
pub fn (c &Context) set_vsync(window Window, is_vsync bool) ! {
	c.android_check_window(window)!
	state := &AndroidWindowState(c.window_state)
	state.is_vsync = is_vsync
	$if !@d.gfx_backend || @d.gfx_backend == 'gl' {
		if state.egl_surface != nil {
			egl_swap_interval(c.gl_state().platform.egl_display, if is_vsync { 1 } else { 0 })
		}
	}
}

// is_vsync returns `true` if `window` paces `present` to the display, or `false` for a stale handle.
pub fn (c &Context) is_vsync(window Window) bool {
	c.android_check_window(window) or { return false }
	return (&AndroidWindowState(c.window_state)).is_vsync
}

pub fn (c &Context) start_window_move(window Window) ! {
	return error('gfx: an Android window can not be moved'@error)
}

pub fn (c &Context) start_window_resize(window Window, edge ResizeEdge) ! {
	return error('gfx: an Android window can not be resized'@error)
}

pub fn (c &Context) set_window_decorated(window Window, is_decorated bool) ! {
	return error('gfx: an Android window has no decorations'@error)
}

pub fn (c &Context) is_window_decorated(window Window) bool {
	return false
}

// set_window_title checks `window`. An Android window has no title, the app label of the manifest is shown.
pub fn (c &Context) set_window_title(window Window, title string) ! {
	c.android_check_window(window)!
}

// set_window_icon checks `window` and `icons`. The launcher icon of the APK is the icon of an Android app.
pub fn (c &Context) set_window_icon(window Window, icons []WindowIcon) ! {
	c.android_check_window(window)!
	check_window_icons(icons)!
}

// set_window_fullscreen hides the status and navigation bars (immersive mode) if `is_fullscreen`, or shows them.
// A `resize` event follows if the native window changes size.
pub fn (c &Context) set_window_fullscreen(window Window, is_fullscreen bool) ! {
	c.android_check_window(window)!
	android.set_fullscreen(is_fullscreen)!
	state := &AndroidWindowState(c.window_state)
	state.is_fullscreen = is_fullscreen
}

// android_set_back_key_handled sets if Back key presses of `window` are passed on to the system.
fn (c &Context) android_set_back_key_handled(window Window, is_handled bool) ! {
	c.android_check_window(window)!
	state := &AndroidWindowState(c.window_state)
	state.is_back_key_handled = is_handled
}

// android_is_back_key_handled returns `true` if Back key presses of `window` are not passed on to the system.
fn (c &Context) android_is_back_key_handled(window Window) bool {
	c.android_check_window(window) or { return false }
	return (&AndroidWindowState(c.window_state)).is_back_key_handled
}

// is_window_fullscreen returns `true` if `window` hides the system bars.
pub fn (c &Context) is_window_fullscreen(window Window) bool {
	c.android_check_window(window) or { return false }
	return (&AndroidWindowState(c.window_state)).is_fullscreen
}

// window_events returns the event queue of `window`.
fn (c &Context) window_events(window Window) !&input.Input {
	c.android_check_window(window)!
	return (&AndroidWindowState(c.window_state)).events
}

pub fn (c &Context) set_window_pos(window Window, x int, y int) ! {
	return error('gfx: an Android window can not be moved'@error)
}

pub fn (c &Context) window_x(window Window) int {
	return 0
}

pub fn (c &Context) window_y(window Window) int {
	return 0
}

// window_width returns the width of `window` in pixels, or `0` for a stale handle.
pub fn (c &Context) window_width(window Window) int {
	c.android_check_window(window) or { return 0 }
	return (&AndroidWindowState(c.window_state)).width
}

// window_height returns the height of `window` in pixels, or `0` for a stale handle.
pub fn (c &Context) window_height(window Window) int {
	c.android_check_window(window) or { return 0 }
	return (&AndroidWindowState(c.window_state)).height
}

// display_infos returns the screen as one display of the window size, or none before `make_window`.
fn (c &Context) display_infos() []DisplayInfo {
	if c.window_state == nil {
		return []DisplayInfo{}
	}
	state :: &AndroidWindowState(c.window_state)
	if !state.is_open {
		return []DisplayInfo{}
	}
	bounds :: Rect{
		w: state.width
		h: state.height
	}
	state.display_infos[0] = DisplayInfo{
		display:       Display{
			id: u32(1)
		}
		bounds:        bounds
		usable_bounds: bounds
		pixel_width:   state.width
		pixel_height:  state.height
		scale:         config.current().density_scale()
		is_primary:    true
	}
	return state.display_infos
}

pub fn (c &Context) pointer_display() Display {
	return c.primary_display()
}

pub fn (c &Context) window_display(window Window) Display {
	return c.primary_display()
}

// poll_event pops the next pending event into `event`, handling activity and input events first.
// poll_event returns `false` if no event is pending.
pub fn (c &Context) poll_event(event &input.Event) bool {
	state := c.android_state() or { return false }
	c.android_pump(state)
	return c.window_poll(state.events, event)
}

// android_set_soft_keyboard shows or hides the soft keyboard through `WActivity`.
fn (c &Context) android_set_soft_keyboard(window Window, is_visible bool) ! {
	c.android_check_window(window)!
	if is_visible {
		android.show_keyboard()!
	} else {
		android.hide_keyboard()!
	}
}
