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
	width               int
	height              int
	x                   int = c_window_pos_auto // screen position, `c_window_pos_auto` or `c_window_pos_centered`
	y                   int = c_window_pos_auto
	display             Display // display of `c_window_pos_auto` and `c_window_pos_centered`, 0 for display of the pointer
	title               string
	is_decorated        bool = true // ask window system for title bar and borders
	sample_count        int = 1 // MSAA samples of the window render target, 1, 2, 4, 8 or 16
	is_vsync            bool = true // pace `present` to the display, see `set_vsync`
	icons               []WindowIcon // sizes of the window icon, see `set_window_icon`
	is_fullscreen       bool // cover the display, see `set_window_fullscreen`
	is_back_key_handled bool // the program handles the Back key, see `set_back_key_handled`
}

// WindowIcon is one size of a window icon, `width * height * 4` bytes of rgba8 `pixels`, rows top to bottom.
pub struct WindowIcon {
	width  int
	height int
	pixels []u8
}

// check_window_icons returns an error if an icon in `icons` has no size or too few pixels.
fn check_window_icons(icons []WindowIcon) ! {
	for icon in icons {
		if icon.width <= 0 || icon.height <= 0 {
			return error('gfx: a window icon needs positive dimensions, got ${icon.width}x${icon.height}'@error)
		}
		if icon.pixels.len < icon.width * icon.height * 4 {
			return error('gfx: a ${icon.width}x${icon.height} window icon needs ${icon.width * icon.height * 4} bytes, pixels holds ${icon.pixels.len}'@error)
		}
	}
}

// largest_window_icon returns the index of the icon in `icons` with the most pixels, or `-1` for no icons.
fn largest_window_icon(icons []WindowIcon) int {
	largest := -1
	for i, icon in icons {
		if largest < 0 || icon.width * icon.height > icons[largest].width * icons[largest].height {
			largest = i
		}
	}
	return largest
}

// closest_window_icon returns the index of the icon in `icons` with a width closest to `size`, larger icons
// before smaller ones, or `-1` for no icons.
fn closest_window_icon(icons []WindowIcon, size int) int {
	closest := -1
	closest_distance := 0
	for i, icon in icons {
		// a smaller icon scales up blurry, so it counts as twice as far
		distance :: if icon.width >= size { icon.width - size } else { (size - icon.width) * 2 }
		if closest < 0 || distance < closest_distance {
			closest = i
			closest_distance = distance
		}
	}
	return closest
}

// DropStore contains the paths of dropped files, path id `first_id + i` is `paths[i]`.
struct DropStore {
	paths        []string
	first_id     int
	polled_count int = -1 // `paths.len` at the last `false` of `poll_event`, `-1` after an event
}

// dropped_path returns the path of file `id`, the `num` of a `drop_file` event, or an empty string for an unknown id.
// NOTE: the path is valid until `poll_event` is called after a `poll_event` returned `false`, do not free it
pub fn (c &Context) dropped_path(id int) string {
	index :: id - c.drops.first_id
	if index < 0 || index >= c.drops.paths.len {
		return ''
	}
	return c.drops.paths[index]
}

// send_drop queues a programmatic drop of files `paths` on `window` at (`x`, `y`), like a drop from the window system.
pub fn (c &Context) send_drop(window Window, x f32, y f32, paths []string) ! {
	events := c.window_events(window)!
	owned_paths := []string{cap: paths.len, @allocator: c.allocator}
	for path in paths {
		owned_paths << path.clone(c.allocator)
	}
	c.queue_drop(events, window.id, x, y, owned_paths)
	owned_paths.free()
}

// queue_drop queues one `drop_file` event per path of `paths` and a `drop_complete` event. The drop store
// takes the strings of `paths`.
fn (c &Context) queue_drop(events &input.Input, window u32, x f32, y f32, paths []string) {
	events.reserve(paths.len + 1)
	for path in paths {
		events.push(input.Event{
			type:   .drop_file
			window: window
			x:      x
			y:      y
			num:    c.drops.first_id + c.drops.paths.len
		})
		c.drops.paths << path
	}
	events.push(input.Event{
		type:   .drop_complete
		window: window
		x:      x
		y:      y
		num:    paths.len
	})
}

// window_poll pops the next event of `events` into `event` and returns `false` if there is none.
// The paths of drops polled before the last `false` are freed.
fn (c &Context) window_poll(events &input.Input, event &input.Event) bool {
	if c.drops.polled_count >= 0 {
		freed_count :: c.drops.polled_count
		for i := 0; i < freed_count; i++ {
			c.allocator.free(c.drops.paths[i].str)
		}
		for i := freed_count; i < c.drops.paths.len; i++ {
			c.drops.paths[i - freed_count] = c.drops.paths[i]
		}
		c.drops.paths.trim(c.drops.paths.len - freed_count)
		c.drops.first_id += freed_count
		c.drops.polled_count = -1
	}
	if events.poll(event) {
		return true
	}
	c.drops.polled_count = c.drops.paths.len
	return false
}

// free_dropped_paths frees all dropped paths.
fn (c &Context) free_dropped_paths() {
	for path in c.drops.paths {
		c.allocator.free(path.str)
	}
	c.drops.paths.clear()
	c.drops.polled_count = -1
}

// file_uri_list_paths returns the local paths of the `file:` URIs in `text/uri-list` text `uri_list` (RFC 2483),
// percent decoded and allocated via `a`. URIs of other schemes and hosts other than `localhost` are skipped.
pub fn file_uri_list_paths(uri_list string, a mem.Allocator) []string {
	alloc :: __pick_allocator(a, context.@allocator)
	paths := []string{@allocator: alloc}
	line_start := 0
	for line_start < int(uri_list.len) {
		line_end := line_start
		for line_end < int(uri_list.len) && uri_list[line_end] != `\n` && uri_list[line_end] != `\r` {
			line_end++
		}
		path :: file_uri_path(uri_list, line_start, line_end, alloc)
		if path.len > 0 {
			paths << path
		}
		line_start = line_end + 1
	}
	return paths
}

// file_uri_path returns the percent decoded path of `file:` URI `text[start..end]`, or an empty string.
fn file_uri_path(text string, start int, end int, a mem.Allocator) string {
	scheme :: 'file:'
	if end - start <= int(scheme.len) || text[start] == `#` {
		return ''
	}
	for i := 0; i < int(scheme.len); i++ {
		if text[start + i] | u8(0x20) != scheme[i] {
			return ''
		}
	}
	path_start := start + int(scheme.len)
	if path_start + 1 < end && text[path_start] == `/` && text[path_start + 1] == `/` {
		// `file://host/path`, only the local host has the files
		host_start :: path_start + 2
		host_end := host_start
		for host_end < end && text[host_end] != `/` {
			host_end++
		}
		host_len :: host_end - host_start
		is_localhost :: host_len == 9 && mem.memcmp(text.str + host_start, 'localhost'.str, 9) == 0
		if host_len != 0 && !is_localhost {
			return ''
		}
		path_start = host_end
	}
	if path_start >= end || text[path_start] != `/` {
		return ''
	}
	decoded := &u8(a.alloc(u64(end - path_start + 1)))
	decoded_len := 0
	i := path_start
	for i < end {
		if text[i] == `%` && i + 2 < end && text[i + 1].is_hex_digit() && text[i + 2].is_hex_digit() {
			decoded[decoded_len] = (hex_digit_value(text[i + 1]) << 4) | hex_digit_value(text[i + 2])
			i += 3
		} else {
			decoded[decoded_len] = text[i]
			i++
		}
		decoded_len++
	}
	decoded[decoded_len] = u8(0)
	return string{
		str: decoded
		len: u32(decoded_len)
	}
}

fn hex_digit_value(digit u8) u8 {
	if digit >= `0` && digit <= `9` {
		return digit - `0`
	}
	return (digit | u8(0x20)) - `a` + 10
}

// set_soft_keyboard shows or hides the on screen keyboard of `window`.
// set_soft_keyboard is a NO-OP on platforms that does not support software keyboards.
pub fn (c &Context) set_soft_keyboard(window Window, is_visible bool) ! {
	// `window_android.w` is not loaded with `-d gfx_window=none`
	$if @os.android && !(@d.gfx_window && @d.gfx_window == 'none') {
		c.android_set_soft_keyboard(window, is_visible)!
	}
}

// set_back_key_handled sets a "Back" key press in window as handled.
// set_back_key_handled is useful for programs that want to avoid closing the app on a Back key press on e.g. Android.
// NOTE: Currently only Android has system Back action on other platforms this is a no-op
pub fn (c &Context) set_back_key_handled(window Window, is_handled bool) ! {
	// the Android window layer is loaded without `-d gfx_window` or with `-d gfx_window=x11`, see `gfx.w`
	$if @os.android && (!@d.gfx_window || @d.gfx_window == 'x11') {
		c.android_set_back_key_handled(window, is_handled)!
	}
}

// is_back_key_handled returns `true` if the program handles the Back key of `window`, see `set_back_key_handled`.
pub fn (c &Context) is_back_key_handled(window Window) bool {
	$if @os.android && (!@d.gfx_window || @d.gfx_window == 'x11') {
		return c.android_is_back_key_handled(window)
	} $else {
		return false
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
