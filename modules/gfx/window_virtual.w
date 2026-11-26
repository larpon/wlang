// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import os.input
$import strconv

c_virtual_displays_default :: '1920x1080' // displays of `-d gfx_window=virtual`
c_virtual_displays :: $run virtual_displays_spec(@d.gfx_window) // `WxH[@scale]` list of the displays, the first is primary

struct VirtualWinSlot {
	generation    u16
	state         ResourceState
	width         int
	height        int
	image         Image
	screen_x      int
	screen_y      int
	is_decorated  bool
	is_vsync      bool
	title         string
	icon_count    int
	is_fullscreen bool
	windowed      Rect // position and size before fullscreen
}

struct VirtualState {
	displays []DisplayInfo
	windows  []VirtualWinSlot
	events   &input.Input
}

fn (c &Context) window_shutdown() {
	if c.window_state == nil {
		return
	}
	virtual_state := &VirtualState(c.window_state)
	for i := 0; i < virtual_state.windows.len; i++ {
		if virtual_state.windows[i].state == .alive {
			c.virtual_destroy_window(virtual_state, i)
		}
	}
	virtual_state.windows.free()
	virtual_state.displays.free()
	virtual_state.events.free()
	c.allocator.free(virtual_state)
	c.window_state = nil
}

// virtual_displays_spec returns the display list of `-d gfx_window=virtual` or `-d gfx_window=virtual:<displays>`.
fn virtual_displays_spec(window string) string {
	if window == 'virtual' {
		return c_virtual_displays_default
	}
	if !window.starts_with('virtual:') {
		panic('gfx: unknown `-d gfx_window=${window}`, expected `none`, `x11`, `virtual` or `virtual:<displays>`')
	}
	spec :: window.all_after('virtual:', context.temp_allocator)
	virtual_display_infos(spec, context.temp_allocator) or { panic(err.msg()) }
	return spec
}

fn (c &Context) virtual_state() &VirtualState {
	if c.window_state != nil {
		return &VirtualState(c.window_state)
	}
	displays :: virtual_display_infos(c_virtual_displays, c.allocator) or {
		panic('(${@code.file}:${@code.line}) unexpected invalid `c_virtual_displays`: ${err.msg()}')
	}
	events :: input.new(event_queue_size: c_event_queue_capacity, allocator: c.allocator) or {
		panic('(${@code.file}:${@code.line}) unexpected event queue error: ${err.msg()}')
	}
	virtual_state := &VirtualState{
		displays:   displays
		windows:    []VirtualWinSlot{len: c_max_windows, @allocator: c.allocator}
		events:     events
		@allocator: c.allocator
	}
	c.window_state = virtual_state
	return virtual_state
}

fn virtual_display_infos(spec string, a mem.Allocator) ![]DisplayInfo {
	display_specs :: spec.split(',', context.temp_allocator)
	infos := []DisplayInfo{cap: display_specs.len, @allocator: a}
	screen_x := 0
	for i, display_spec in display_specs {
		info := virtual_display_info(display_spec) or {
			infos.free()
			return err
		}
		info.display = Display{
			id: u32(i + 1)
		}
		info.bounds.x = screen_x
		info.usable_bounds = info.bounds
		info.is_primary = i == 0
		name :: 'VIRTUAL-${i + 1}'@temp
		info.set_name(name.str, int(name.len))
		screen_x += info.bounds.w
		infos << info
	}
	return infos
}

fn invalid_virtual_display(display_spec string) !DisplayInfo {
	return error('gfx: invalid display "${display_spec}" in `-d gfx_window=virtual:<displays>`, expected `WxH` or `WxH@scale`'@error)
}

fn virtual_display_info(display_spec string) !DisplayInfo {
	ta :: context.temp_allocator
	size_spec := display_spec
	scale := f32(1.0)
	at_index :: display_spec.index_u8(`@`)
	if at_index >= 0 {
		size_spec = display_spec.substr(0, at_index, ta)
		scale_spec :: display_spec.substr(at_index + 1, int(display_spec.len), ta)
		scale = f32(strconv.atof64(scale_spec) or { return invalid_virtual_display(display_spec) })
		if scale <= 0.0 {
			return invalid_virtual_display(display_spec)
		}
	}
	x_index :: size_spec.index_u8(`x`)
	if x_index <= 0 || x_index == int(size_spec.len) - 1 {
		return invalid_virtual_display(display_spec)
	}
	width_spec :: size_spec.substr(0, x_index, ta)
	height_spec :: size_spec.substr(x_index + 1, int(size_spec.len), ta)
	if !width_spec.contains_only('0123456789') || !height_spec.contains_only('0123456789') {
		return invalid_virtual_display(display_spec)
	}
	pixel_width :: width_spec.int()
	pixel_height :: height_spec.int()
	bounds :: Rect{
		w: int(f32(pixel_width) / scale)
		h: int(f32(pixel_height) / scale)
	}
	if bounds.w <= 0 || bounds.h <= 0 {
		return invalid_virtual_display(display_spec)
	}
	return DisplayInfo{
		bounds:       bounds
		pixel_width:  pixel_width
		pixel_height: pixel_height
		scale:        scale
	}
}

fn virtual_window_handle(virtual_state &VirtualState, slot_index int) Window {
	return Window{
		id: (u32(virtual_state.windows[slot_index].generation) << u32(16)) | u32(slot_index + 1)
	}
}

pub fn (c &Context) make_window(desc WindowDesc) !Window {
	if !c.valid {
		return error('gfx: make_window called on an invalid context'@error)
	}
	if desc.width <= 0 || desc.height <= 0 {
		return error('gfx: make_window needs positive dimensions, got ${desc.width}x${desc.height}'@error)
	}
	check_window_icons(desc.icons)!
	virtual_state := c.virtual_state()
	for i := 0; i < virtual_state.windows.len; i++ {
		if virtual_state.windows[i].state == .free {
			window := &virtual_state.windows[i]
			window.title = (if desc.title.len > 0 { desc.title } else { 'W gfx' }).clone(c.allocator)
			window.icon_count = desc.icons.len
			window.image = c.make_image(width: desc.width, height: desc.height, sample_count: desc.sample_count)!
			window.width = desc.width
			window.height = desc.height
			window.is_decorated = desc.is_decorated
			window.is_vsync = desc.is_vsync
			place_bounds :: c.window_place_bounds(desc)
			window.screen_x = window_place_coord(desc.x, place_bounds.x, place_bounds.w, desc.width)
			window.screen_y = window_place_coord(desc.y, place_bounds.y, place_bounds.h, desc.height)
			window.state = .alive
			if window.generation == u16(0) {
				window.generation = u16(1)
			}
			handle :: virtual_window_handle(virtual_state, i)
			if desc.is_fullscreen {
				c.set_window_fullscreen(handle, true)!
			}
			return handle
		}
	}
	return error('gfx: window pool exhausted (${virtual_state.windows.len} slots, tweak with `-d gfx_max_windows=N`)'@error)
}

fn (c &Context) virtual_destroy_window(virtual_state &VirtualState, slot_index int) {
	window := &virtual_state.windows[slot_index]
	if window.title.len > 0 {
		c.allocator.free(window.title.str)
		window.title = ''
	}
	if window.image.id != u32(0) {
		c.destroy_image(window.image)
		window.image = Image{
			id: u32(0)
		}
	}
	window.state = .free
	window.generation++
	if window.generation == u16(0) {
		window.generation = u16(1)
	}
}

pub fn (c &Context) close_window(window Window) {
	slot_index :: c.window_index(window) or { return }
	virtual_state :: &VirtualState(c.window_state)
	c.virtual_destroy_window(virtual_state, slot_index)
	virtual_state.events.drop_window(window.id)
}

fn (c &Context) window_index(window Window) !int {
	if c.window_state == nil {
		return error('gfx: no window system connection'@error)
	}
	virtual_state :: &VirtualState(c.window_state)
	slot_index :: int(window.id & u32(0xffff)) - 1
	generation :: u16(window.id >> u32(16))
	if slot_index < 0 || slot_index >= virtual_state.windows.len {
		return error('gfx: invalid window handle'@error)
	}
	if virtual_state.windows[slot_index].state != .alive || virtual_state.windows[slot_index].generation != generation {
		return error('gfx: stale window handle'@error)
	}
	return slot_index
}

fn (c &Context) virtual_window(window Window) !&VirtualWinSlot {
	slot_index :: c.window_index(window)!
	virtual_state := &VirtualState(c.window_state)
	return &virtual_state.windows[slot_index]
}

// window_image returns the render target of `window`.
pub fn (c &Context) window_image(window Window) !Image {
	slot :: c.virtual_window(window)!
	return slot.image
}

// window_should_close returns `false` for live windows, nobody can ask a virtual window to close.
pub fn (c &Context) window_should_close(window Window) bool {
	c.virtual_window(window) or { return true }
	return false
}

// present checks `window` and returns at once, `window_image` keeps the frame for `read_pixels`.
pub fn (c &Context) present(window Window) ! {
	slot :: c.virtual_window(window)!
	c.image_slot(slot.image)!
}

// set_vsync sets the vsync flag of `window`, `present` is never paced.
pub fn (c &Context) set_vsync(window Window, is_vsync bool) ! {
	slot := c.virtual_window(window)!
	slot.is_vsync = is_vsync
}

// is_vsync returns the vsync flag of `window`, or `false` for a stale handle.
pub fn (c &Context) is_vsync(window Window) bool {
	slot :: c.virtual_window(window) or { return false }
	return slot.is_vsync
}

// start_window_move checks `window`, there is no window manager to move it.
pub fn (c &Context) start_window_move(window Window) ! {
	c.virtual_window(window)!
}

// start_window_resize checks `window`, there is no window manager to resize it.
pub fn (c &Context) start_window_resize(window Window, edge ResizeEdge) ! {
	c.virtual_window(window)!
}

// set_window_decorated sets the decoration flag of `window`.
pub fn (c &Context) set_window_decorated(window Window, is_decorated bool) ! {
	slot := c.virtual_window(window)!
	slot.is_decorated = is_decorated
}

// is_window_decorated returns the decoration flag of `window`, or `false` for a stale handle.
pub fn (c &Context) is_window_decorated(window Window) bool {
	slot :: c.virtual_window(window) or { return false }
	return slot.is_decorated
}

// set_window_pos moves `window` to (`x`, `y`) on the screen.
pub fn (c &Context) set_window_pos(window Window, x int, y int) ! {
	slot := c.virtual_window(window)!
	slot.screen_x = x
	slot.screen_y = y
}

// window_x returns the screen x position of `window`, or `0` for a stale handle.
pub fn (c &Context) window_x(window Window) int {
	slot :: c.virtual_window(window) or { return 0 }
	return slot.screen_x
}

// window_y returns the screen y position of `window`, or `0` for a stale handle.
pub fn (c &Context) window_y(window Window) int {
	slot :: c.virtual_window(window) or { return 0 }
	return slot.screen_y
}

// window_width returns the width of `window` in pixels, or `0` for a stale handle.
pub fn (c &Context) window_width(window Window) int {
	slot :: c.virtual_window(window) or { return 0 }
	return slot.width
}

// window_height returns the height of `window` in pixels, or `0` for a stale handle.
pub fn (c &Context) window_height(window Window) int {
	slot :: c.virtual_window(window) or { return 0 }
	return slot.height
}

// display_infos returns the emulated displays.
fn (c &Context) display_infos() []DisplayInfo {
	return c.virtual_state().displays
}

// pointer_display returns the primary display, or 0 `Display`.
pub fn (c &Context) pointer_display() Display {
	return c.primary_display()
}

// window_display returns the display containing the center of `window`, or 0 `Display`.
pub fn (c &Context) window_display(window Window) Display {
	slot :: c.virtual_window(window) or { return Display{} }
	return c.display_at(slot.screen_x + (slot.width / 2), slot.screen_y + (slot.height / 2))
}

// set_window_title sets the title of `window`.
pub fn (c &Context) set_window_title(window Window, title string) ! {
	slot := c.virtual_window(window)!
	if slot.title.len > 0 {
		c.allocator.free(slot.title.str)
	}
	slot.title = title.clone(c.allocator)
}

// set_window_icon checks `icons` and keeps their count, there is no window system to show them.
pub fn (c &Context) set_window_icon(window Window, icons []WindowIcon) ! {
	slot := c.virtual_window(window)!
	check_window_icons(icons)!
	slot.icon_count = icons.len
}

// set_window_fullscreen makes `window` cover its display if `is_fullscreen`, or restores its position and size.
// A `resize` event follows.
pub fn (c &Context) set_window_fullscreen(window Window, is_fullscreen bool) ! {
	slot := c.virtual_window(window)!
	if slot.is_fullscreen == is_fullscreen {
		return
	}
	bounds := slot.windowed
	if is_fullscreen {
		slot.windowed = Rect{
			x: slot.screen_x
			y: slot.screen_y
			w: slot.width
			h: slot.height
		}
		info :: c.display_info(c.window_display(window)) or { c.display_info(c.primary_display())! }
		bounds = Rect{
			x: info.bounds.x
			y: info.bounds.y
			w: info.pixel_width
			h: info.pixel_height
		}
	}
	image_slot := c.image_slot(slot.image)!
	c.backend_discard_image(image_slot)
	image_slot.desc.width = bounds.w
	image_slot.desc.height = bounds.h
	c.backend_make_image(image_slot)!
	slot.screen_x = bounds.x
	slot.screen_y = bounds.y
	slot.width = bounds.w
	slot.height = bounds.h
	slot.is_fullscreen = is_fullscreen
	c.virtual_state().events.push(input.Event{
		type:   .resize
		window: window.id
		x:      f32(bounds.w)
		y:      f32(bounds.h)
	})
}

// is_window_fullscreen returns `true` if `window` covers its display.
pub fn (c &Context) is_window_fullscreen(window Window) bool {
	slot :: c.virtual_window(window) or { return false }
	return slot.is_fullscreen
}

// window_events returns the event queue of `window`.
fn (c &Context) window_events(window Window) !&input.Input {
	c.virtual_window(window)!
	return c.virtual_state().events
}

// poll_event pops the next pending event into `event`. The virtual window system has no input, only events
// of `send_drop` arrive. Returns `false` if no event is pending.
pub fn (c &Context) poll_event(event &input.Event) bool {
	if c.window_state == nil {
		return false
	}
	return c.window_poll(c.virtual_state().events, event)
}
