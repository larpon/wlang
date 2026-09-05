// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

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

// WindowDesc configures `make_window`.
@[params]
pub struct WindowDesc {
	width        int
	height       int
	x            int = c_window_pos_auto // screen position on X11, see `set_window_pos`
	y            int = c_window_pos_auto
	title        string
	is_decorated bool = true // ask window system for title bar and borders
	sample_count int = 1 // MSAA samples of the window render target, 1, 2, 4, 8 or 16
	is_vsync     bool = true // pace `present` to the display, see `set_vsync`
}

// window_grow_scratch returns `scratch` grown to at least `byte_count` bytes, freeing the old memory if it reallocates.
fn (c &Context) window_grow_scratch(scratch []u8, byte_count int) []u8 {
	if scratch.len >= byte_count {
		return scratch
	}
	if scratch.len > 0 {
		scratch.free()
	}
	return []u8{len: byte_count, @allocator: c.allocator}
}

// window_present_pixels returns the CPU side rgba8 pixels of window render target `img`, read back into
// `scratch` from GPU memory of accelerated backends.
fn (c &Context) window_present_pixels(img Image, scratch []u8) !&u8 {
	slot := c.image_slot(img)!
	if slot.pixels != nil {
		return slot.pixels
	}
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
