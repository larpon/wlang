// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import os.input

c_max_windows :: $if @d.gfx_max_windows {
	@d.gfx_max_windows
} $else {
	16
}
c_event_queue_capacity :: $if @d.gfx_event_queue {
	@d.gfx_event_queue
} $else {
	256
}

// Window is a handle to an OS window in `Context`. 0 `Window` is invalid.
pub struct Window {
	id u32
}

pub c_window_pos_auto :: -1000000 // let window system place the window
pub c_window_pos_centered :: -1000001 // center the window on `WindowDesc.display`

// Display is a handle to a desktop monitor.
pub struct Display {
	id u32 // 0 `Display` is invalid.
}

pub c_display_name_max :: 32 // max byte length of `DisplayInfo.name()`

pub struct DisplayInfo {
	display       Display
	bounds        Rect // position and size in screen coordinates
	usable_bounds Rect // `bounds` without panels and docks
	pixel_width   int // current display mode width in pixels
	pixel_height  int
	scale         f32 = 1.0 // pixels per screen coordinate
	is_primary    bool
	name_bytes    [c_display_name_max]u8
	name_len      int
}

// name returns the connector name of the display, or an empty string.
// NOTE: do not free the string returned from this method
pub fn (d &DisplayInfo) name() string {
	return string{
		str: &d.name_bytes[0]
		len: u32(d.name_len)
	}
}

// eq returns `true` if `d` and `other` describe the same display with the same properties.
pub fn (d &DisplayInfo) eq(other &DisplayInfo) bool {
	return d.display.id == other.display.id && d.bounds.eq(&other.bounds) && d.usable_bounds.eq(&other.usable_bounds) && d.pixel_width == other.pixel_width && d.pixel_height == other.pixel_height && d.scale == other.scale && d.is_primary == other.is_primary && d.name() == other.name()
}

fn (d &DisplayInfo) set_name(bytes &u8, byte_count int) {
	d.name_len = if byte_count < c_display_name_max { byte_count } else { c_display_name_max }
	mem.memcpy(&d.name_bytes[0], bytes, isize(d.name_len))
}

// WindowDesc configures `make_window`.
@[params]
pub struct WindowDesc {
	width        int
	height       int
	x            int = c_window_pos_auto // screen position, `c_window_pos_auto` or `c_window_pos_centered`
	y            int = c_window_pos_auto
	display      Display // display of `c_window_pos_auto` and `c_window_pos_centered`, 0 for display of the pointer
	title        string
	is_decorated bool = true // ask window system for title bar and borders
	sample_count int = 1 // MSAA samples of the window render target, 1, 2, 4, 8 or 16
	is_vsync     bool = true // pace `present` to the display, see `set_vsync`
}

// set_soft_keyboard shows or hides the on screen keyboard of `window`.
// set_soft_keyboard is a NO-OP on platforms that does not support software keyboards.
pub fn (c &Context) set_soft_keyboard(window Window, is_visible bool) ! {
	// `window_android.w` is not loaded with `-d gfx_window=none`
	$if @os.android && !(@d.gfx_window && @d.gfx_window == 'none') {
		c.android_set_soft_keyboard(window, is_visible)!
	}
}

// window_grow_scratch grows `scratch` to at least `byte_count` bytes, freeing the old memory if it reallocates.
fn (c &Context) window_grow_scratch(scratch &[]u8, byte_count int) {
	if scratch.len >= byte_count {
		return
	}
	if scratch.len > 0 {
		scratch.free()
	}
	*scratch = []u8{len: byte_count, @allocator: c.allocator}
}

// window_present_pixels returns the CPU side rgba8 pixels of window render target `img`, read back into
// `scratch` from GPU memory of accelerated backends.
fn (c &Context) window_present_pixels(img Image, scratch []u8) !&u8 {
	slot :: c.image_slot(img)!
	if slot.pixels != nil {
		return slot.pixels
	}
	// TODO: this is likely too slow and should likely be optional
	c.read_pixels(img, scratch)!
	return &u8(scratch.data)
}

// ResizeEdge is the edge or corner an interactive resize pulls, with `xdg_toplevel.resize` and
// `_NET_WM_MOVERESIZE` values.
pub enum ResizeEdge {
	none         = 0
	top          = 1
	bottom       = 2
	left         = 4
	top_left     = 5
	bottom_left  = 6
	right        = 8
	top_right    = 9
	bottom_right = 10
}

// displays returns all displays. The primary display is the first.
pub fn (c &Context) displays(a mem.Allocator) []Display {
	infos :: c.display_infos()
	displays := []Display{cap: infos.len, @allocator: a}
	primary :: c.primary_display()
	if primary.id != u32(0) {
		displays << primary
	}
	for info in infos {
		if info.display.id != primary.id {
			displays << info.display
		}
	}
	return displays
}

// display_info returns `DisplayInfo` for `display`.
pub fn (c &Context) display_info(display Display) !DisplayInfo {
	for info in c.display_infos() {
		if info.display.id == display.id {
			return info
		}
	}
	return error('gfx: no display id ${display.id}'@error)
}

// primary_display returns primary display, or 0 `Display` if no displays are available.
pub fn (c &Context) primary_display() Display {
	infos :: c.display_infos()
	for info in infos {
		if info.is_primary {
			return info.display
		}
	}
	return if infos.len > 0 { infos[0].display } else { Display{} }
}

// display_at returns the display containing screen point (`x`, `y`), or 0 `Display`.
pub fn (c &Context) display_at(x int, y int) Display {
	for info in c.display_infos() {
		bounds :: info.bounds
		if x >= bounds.x && y >= bounds.y && x < bounds.x + bounds.w && y < bounds.y + bounds.h {
			return info.display
		}
	}
	return Display{}
}

// window_place_bounds returns the bounding rectangle of the *usable* parts of the display, empty `Rect` otherwise.
// 0 `desc.display` is the display of the pointer, or primary display if pointer is not a display for some reason.
fn (c &Context) window_place_bounds(desc WindowDesc) Rect {
	display := desc.display
	if display.id == u32(0) {
		display = c.pointer_display()
	}
	if display.id == u32(0) {
		display = c.primary_display()
	}
	info :: c.display_info(display) or { return Rect{} }
	return info.usable_bounds
}

fn window_place_coord(pos int, display_start int, display_size int, window_size int) int {
	if pos == c_window_pos_centered {
		return display_start + ((display_size - window_size) / 2)
	}
	if pos == c_window_pos_auto {
		return display_start
	}
	return pos
}

// queue_display_events queues `display_added`, `display_removed` and `display_changed` events.
fn queue_display_events(events &input.Input, old_infos []DisplayInfo, new_infos []DisplayInfo) {
	for old_info in old_infos {
		new_index :: display_info_index(new_infos, old_info.display)
		if new_index < 0 {
			events.push(input.Event{
				type: .display_removed
				num:  int(old_info.display.id)
			})
		} else if !old_info.eq(&new_infos[new_index]) {
			events.push(input.Event{
				type: .display_changed
				num:  int(old_info.display.id)
			})
		}
	}
	for new_info in new_infos {
		if display_info_index(old_infos, new_info.display) < 0 {
			events.push(input.Event{
				type: .display_added
				num:  int(new_info.display.id)
			})
		}
	}
}

// display_info_index returns the index of the info of `display` in `infos`, or `-1`.
fn display_info_index(infos []DisplayInfo, display Display) int {
	for i, info in infos {
		if info.display.id == display.id {
			return i
		}
	}
	return -1
}
