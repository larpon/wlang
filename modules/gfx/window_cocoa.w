// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import dl
$import os.input

// The Cocoa window backend calls AppKit through the Objective-C runtime and all C functions come from `dl.sym`.

c_cocoa_objc_path :: '/usr/lib/libobjc.A.dylib'
c_cocoa_appkit_path :: '/System/Library/Frameworks/AppKit.framework/AppKit'
c_cocoa_core_graphics_path :: '/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics'
c_cocoa_core_foundation_path :: '/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation'
c_cocoa_quartz_core_path :: '/System/Library/Frameworks/QuartzCore.framework/QuartzCore'

c_cocoa_style_decorated :: u64(15) // `NSWindowStyleMask` titled, closable, miniaturizable and resizable
c_cocoa_style_borderless :: u64(0)
c_cocoa_style_fullscreen :: u64(1) << 14 // `NSWindowStyleMaskFullScreen`
c_cocoa_collection_fullscreen_primary :: u64(1) << 7 // `NSWindowCollectionBehaviorFullScreenPrimary`
c_cocoa_activation_regular :: u64(0) // `NSApplicationActivationPolicyRegular`
c_cocoa_event_mask_any :: ~u64(0) // `NSEventMaskAny`
c_cocoa_image_alpha_none_skip_last :: u32(5) // `kCGImageAlphaNoneSkipLast`, rgbx bytes
c_cocoa_image_alpha_last :: u32(3) // `kCGImageAlphaLast`, rgba bytes

// `NSEventType`
c_cocoa_event_left_down :: u64(1)
c_cocoa_event_left_up :: u64(2)
c_cocoa_event_right_down :: u64(3)
c_cocoa_event_right_up :: u64(4)
c_cocoa_event_mouse_moved :: u64(5)
c_cocoa_event_left_dragged :: u64(6)
c_cocoa_event_right_dragged :: u64(7)
c_cocoa_event_key_down :: u64(10)
c_cocoa_event_key_up :: u64(11)
c_cocoa_event_flags_changed :: u64(12)
c_cocoa_event_scroll_wheel :: u64(22)
c_cocoa_event_other_down :: u64(25)
c_cocoa_event_other_up :: u64(26)
c_cocoa_event_other_dragged :: u64(27)

// `NSEventModifierFlags`
c_cocoa_flag_caps_lock :: u64(1) << 16
c_cocoa_flag_shift :: u64(1) << 17
c_cocoa_flag_control :: u64(1) << 18
c_cocoa_flag_option :: u64(1) << 19
c_cocoa_flag_command :: u64(1) << 20

c_cocoa_scroll_pixels_per_step :: 10.0 // trackpad scroll pixels counted as one wheel step

@[c_abi]
alias CocoaPtrFn = fn () &void

@[c_abi]
alias CocoaPtrOfPtrFn = fn (arg &void) &void

@[c_abi]
alias CocoaReleaseFn = fn (arg &void)

@[c_abi]
alias CocoaAllocateClassFn = fn (super_class &void, name &char, extra_bytes usize) &void

@[c_abi]
alias CocoaAddMethodFn = fn (class &void, selector &void, imp &void, types &char) i8

@[c_abi]
alias CocoaDataCreateFn = fn (allocator &void, bytes &u8, length isize) &void

@[c_abi]
alias CocoaImageCreateFn = fn (width usize, height usize, bits_per_component usize, bits_per_pixel usize, bytes_per_row usize, color_space &void, bitmap_info u32, provider &void, decode &void, should_interpolate i8, intent i32) &void

// `objc_msgSend` signatures, the receiver and selector first
@[c_abi]
alias CocoaSendFn = fn (receiver &void, selector &void) &void

@[c_abi]
alias CocoaSendPtrFn = fn (receiver &void, selector &void, arg &void) &void

@[c_abi]
alias CocoaSendPtrPtrFn = fn (receiver &void, selector &void, arg &void, arg2 &void) &void

@[c_abi]
alias CocoaSendPtrU64Fn = fn (receiver &void, selector &void, arg &void, arg2 u64) &void

@[c_abi]
alias CocoaSendU64Fn = fn (receiver &void, selector &void, arg u64) &void

@[c_abi]
alias CocoaSendBoolFn = fn (receiver &void, selector &void, arg i8) &void

@[c_abi]
alias CocoaSendF64Fn = fn (receiver &void, selector &void, arg f64) &void

@[c_abi]
alias CocoaSendPairFn = fn (receiver &void, selector &void, a f64, b f64) &void

@[c_abi]
alias CocoaSendPtrPairFn = fn (receiver &void, selector &void, arg &void, a f64, b f64) &void

@[c_abi]
alias CocoaGetU64Fn = fn (receiver &void, selector &void) u64

@[c_abi]
alias CocoaGetU64OfPtrFn = fn (receiver &void, selector &void, arg &void) u64

@[c_abi]
alias CocoaGetF64Fn = fn (receiver &void, selector &void) f64

@[c_abi]
alias CocoaNextEventFn = fn (receiver &void, selector &void, mask u64, until_date &void, mode &void, is_dequeue i8) &void

// CocoaRect mirrors `NSRect`, origin at the bottom left of the primary display.
struct CocoaRect {
	x f64
	y f64
	w f64
	h f64
}

// CocoaPoint mirrors `NSPoint`.
struct CocoaPoint {
	x f64
	y f64
}

// CocoaSlot is one preallocated Cocoa window pool entry.
struct CocoaSlot {
	generation   u16
	state        ResourceState
	width        int // pixels
	height       int
	scale        f64 // pixels per point
	image        Image
	window       &void // `NSWindow`
	view         &void // content `NSView`
	layer        &void // `CALayer` of `view`
	client_x     int // screen position of the content area in points, top left origin
	client_y     int
	is_decorated bool
	is_vsync     bool
	is_focused   bool
	should_close bool
}

// CocoaState is the per `Context` state of the Cocoa window backend.
struct CocoaState {
	context           &Context
	events            &input.Input
	windows           []CocoaSlot
	displays          []DisplayInfo
	display_numbers   []u32 // `NSScreenNumber` of all displays seen, the index + 1 is the display id
	readback_scratch  []u8
	app               &void // `NSApplication`
	window_class      &void // `NSWindow` subclass that can become key without a title bar
	delegate          &void // `NSWindowDelegate` of all windows
	distant_past      &void
	run_loop_mode     &void
	color_space       &void
	get_class         CocoaPtrOfPtrFn
	register_selector CocoaPtrOfPtrFn
	allocate_class    CocoaAllocateClassFn
	add_method        CocoaAddMethodFn
	register_class    CocoaReleaseFn
	pool_push         CocoaPtrFn
	pool_pop          CocoaReleaseFn
	cf_data_create    CocoaDataCreateFn
	cf_release        CocoaReleaseFn
	provider_create   CocoaPtrOfPtrFn
	provider_release  CocoaReleaseFn
	image_create      CocoaImageCreateFn
	image_release     CocoaReleaseFn
	send              CocoaSendFn
	send_ptr          CocoaSendPtrFn
	send_ptr_ptr      CocoaSendPtrPtrFn
	send_ptr_u64      CocoaSendPtrU64Fn
	send_u64          CocoaSendU64Fn
	send_bool         CocoaSendBoolFn
	send_f64          CocoaSendF64Fn
	send_pair         CocoaSendPairFn
	send_ptr_pair     CocoaSendPtrPairFn
	get_u64           CocoaGetU64Fn
	get_u64_of_ptr    CocoaGetU64OfPtrFn
	get_f64           CocoaGetF64Fn
	next_event        CocoaNextEventFn
}

// __cocoa_state is the state the Objective-C method callbacks of the window delegate reach.
__cocoa_state := &void(nil)

fn (c &Context) window_shutdown() {
	if c.window_state == nil {
		return
	}
	cs := &CocoaState(c.window_state)
	pool :: cs.pool_push()
	for i := 0; i < cs.windows.len; i++ {
		if cs.windows[i].state == .alive {
			c.cocoa_destroy_window(cs, i)
		}
	}
	cs.send(cs.delegate, cs.sel('release'))
	cs.send(cs.distant_past, cs.sel('release'))
	cs.send(cs.run_loop_mode, cs.sel('release'))
	cs.cf_release(cs.color_space)
	cs.pool_pop(pool)
	if cs.readback_scratch.len > 0 {
		cs.readback_scratch.free()
	}
	cs.events.free()
	cs.windows.free()
	cs.displays.free()
	cs.display_numbers.free()
	if __cocoa_state == &void(cs) {
		__cocoa_state = nil
	}
	c.allocator.free(cs)
	c.window_state = nil
}

fn cocoa_open_library(path string) !&void {
	handle :: dl.open(path, dl.c_rtld_now)
	if handle == nil {
		return error('gfx: can not load ${path}'@error)
	}
	return handle
}

fn cocoa_symbol(handle &void, name string) !&void {
	address :: dl.sym(handle, name)
	if address == nil {
		return error('gfx: Cocoa symbol `${name}` not found'@error)
	}
	return address
}

// cocoa_state returns the window system state, starting the shared `NSApplication` on first use.
fn (c &Context) cocoa_state() !&CocoaState {
	if c.window_state != nil {
		return &CocoaState(c.window_state)
	}
	objc :: cocoa_open_library(c_cocoa_objc_path)!
	cocoa_open_library(c_cocoa_appkit_path)!
	cocoa_open_library(c_cocoa_quartz_core_path)!
	core_graphics :: cocoa_open_library(c_cocoa_core_graphics_path)!
	core_foundation :: cocoa_open_library(c_cocoa_core_foundation_path)!
	msg_send :: cocoa_symbol(objc, 'objc_msgSend')!
	cs := &CocoaState{
		context:           c
		events:            input.new(event_queue_size: c_event_queue_capacity, allocator: c.allocator)!
		windows:           []CocoaSlot{len: c_max_windows, @allocator: c.allocator}
		displays:          []DisplayInfo{@allocator: c.allocator}
		display_numbers:   []u32{@allocator: c.allocator}
		get_class:         CocoaPtrOfPtrFn(cocoa_symbol(objc, 'objc_getClass')!)
		register_selector: CocoaPtrOfPtrFn(cocoa_symbol(objc, 'sel_registerName')!)
		allocate_class:    CocoaAllocateClassFn(cocoa_symbol(objc, 'objc_allocateClassPair')!)
		add_method:        CocoaAddMethodFn(cocoa_symbol(objc, 'class_addMethod')!)
		register_class:    CocoaReleaseFn(cocoa_symbol(objc, 'objc_registerClassPair')!)
		pool_push:         CocoaPtrFn(cocoa_symbol(objc, 'objc_autoreleasePoolPush')!)
		pool_pop:          CocoaReleaseFn(cocoa_symbol(objc, 'objc_autoreleasePoolPop')!)
		cf_data_create:    CocoaDataCreateFn(cocoa_symbol(core_foundation, 'CFDataCreate')!)
		cf_release:        CocoaReleaseFn(cocoa_symbol(core_foundation, 'CFRelease')!)
		provider_create:   CocoaPtrOfPtrFn(cocoa_symbol(core_graphics, 'CGDataProviderCreateWithCFData')!)
		provider_release:  CocoaReleaseFn(cocoa_symbol(core_graphics, 'CGDataProviderRelease')!)
		image_create:      CocoaImageCreateFn(cocoa_symbol(core_graphics, 'CGImageCreate')!)
		image_release:     CocoaReleaseFn(cocoa_symbol(core_graphics, 'CGImageRelease')!)
		send:              CocoaSendFn(msg_send)
		send_ptr:          CocoaSendPtrFn(msg_send)
		send_ptr_ptr:      CocoaSendPtrPtrFn(msg_send)
		send_ptr_u64:      CocoaSendPtrU64Fn(msg_send)
		send_u64:          CocoaSendU64Fn(msg_send)
		send_bool:         CocoaSendBoolFn(msg_send)
		send_f64:          CocoaSendF64Fn(msg_send)
		send_pair:         CocoaSendPairFn(msg_send)
		send_ptr_pair:     CocoaSendPtrPairFn(msg_send)
		get_u64:           CocoaGetU64Fn(msg_send)
		get_u64_of_ptr:    CocoaGetU64OfPtrFn(msg_send)
		get_f64:           CocoaGetF64Fn(msg_send)
		next_event:        CocoaNextEventFn(msg_send)
		@allocator:        c.allocator
	}
	color_space_create :: CocoaPtrFn(cocoa_symbol(core_graphics, 'CGColorSpaceCreateDeviceRGB')!)
	cs.color_space = color_space_create()
	pool :: cs.pool_push()
	cs.app = cs.send(cs.class_of('NSApplication'), cs.sel('sharedApplication'))
	// a program started from a terminal has no bundle, the regular policy gives it a Dock icon and keyboard focus
	cs.send_u64(cs.app, cs.sel('setActivationPolicy:'), c_cocoa_activation_regular)
	cs.send(cs.app, cs.sel('finishLaunching'))
	cs.send_bool(cs.app, cs.sel('activateIgnoringOtherApps:'), i8(1))
	cs.distant_past = cs.send(cs.send(cs.class_of('NSDate'), cs.sel('distantPast')), cs.sel('retain'))
	cs.run_loop_mode = cs.send(cs.ns_string('kCFRunLoopDefaultMode'), cs.sel('retain'))
	cs.window_class = cs.make_window_class()
	cs.delegate = cs.send(cs.send(cs.make_delegate_class(), cs.sel('alloc')), cs.sel('init'))
	cs.pool_pop(pool)
	c.window_state = cs
	__cocoa_state = cs
	cs.displays.free()
	cs.displays = cs.read_displays()
	return cs
}

fn (cs &CocoaState) make_window_class() &void {
	class := cs.class_of('WGfxWindow')
	if class != nil {
		return class
	}
	class = cs.allocate_class(cs.class_of('NSWindow'), c'WGfxWindow', 0)
	// a borderless `NSWindow` can not become key and gets no key events
	cs.add_method(class, cs.sel('canBecomeKeyWindow'), &void(cocoa_return_yes), c'c@:')
	cs.add_method(class, cs.sel('canBecomeMainWindow'), &void(cocoa_return_yes), c'c@:')
	cs.register_class(class)
	return class
}

fn (cs &CocoaState) make_delegate_class() &void {
	class := cs.class_of('WGfxWindowDelegate')
	if class != nil {
		return class
	}
	class = cs.allocate_class(cs.class_of('NSObject'), c'WGfxWindowDelegate', 0)
	cs.add_method(class, cs.sel('windowShouldClose:'), &void(cocoa_window_should_close), c'c@:@')
	cs.register_class(class)
	return class
}

// cocoa_return_yes is the `canBecomeKeyWindow` and `canBecomeMainWindow` method of gfx windows.
fn cocoa_return_yes(receiver &void, selector &void) i8 {
	return i8(1)
}

// cocoa_window_should_close is the `windowShouldClose:` method of the window delegate. It queues a `window_close`
// event and keeps window `sender` open, `close_window` closes it.
fn cocoa_window_should_close(receiver &void, selector &void, sender &void) i8 {
	if __cocoa_state != nil {
		cs := &CocoaState(__cocoa_state)
		slot_index :: cs.slot_index_of(sender)
		if slot_index >= 0 {
			cs.windows[slot_index].should_close = true
			cs.queue_event(slot_index, .window_close, 0.0, 0.0, .mouse_none, .key_none, 0)
		}
	}
	return i8(0)
}

fn (cs &CocoaState) class_of(name string) &void {
	return cs.get_class(&char(name.str))
}

fn (cs &CocoaState) sel(name string) &void {
	return cs.register_selector(&char(name.str))
}

// ns_string returns an autoreleased `NSString` of `text`.
fn (cs &CocoaState) ns_string(text string) &void {
	c_text :: text.clone(cs.context.allocator)
	ns_text :: cs.send_ptr(cs.class_of('NSString'), cs.sel('stringWithUTF8String:'), &void(c_text.str))
	cs.context.allocator.free(c_text.str)
	return ns_text
}

// is_true returns `true` if `BOOL` method `selector` of `receiver` returns `YES`.
fn (cs &CocoaState) is_true(receiver &void, selector string) bool {
	// only the low byte of a returned `BOOL` is set
	return (cs.get_u64(receiver, cs.sel(selector)) & u64(0xff)) != u64(0)
}

fn (cs &CocoaState) rect_of(receiver &void, key string) CocoaRect {
	rect := CocoaRect{}
	value :: cs.send_ptr(receiver, cs.sel('valueForKey:'), cs.ns_string(key))
	if value != nil {
		cs.send_ptr_u64(value, cs.sel('getValue:size:'), &void(&rect), u64($sizeof(CocoaRect)))
	}
	return rect
}

fn (cs &CocoaState) point_of(receiver &void, key string) CocoaPoint {
	point := CocoaPoint{}
	value :: cs.send_ptr(receiver, cs.sel('valueForKey:'), cs.ns_string(key))
	if value != nil {
		cs.send_ptr_u64(value, cs.sel('getValue:size:'), &void(&point), u64($sizeof(CocoaPoint)))
	}
	return point
}

// primary_height returns the height of the primary display in points, the flip of the bottom left origin of Cocoa.
fn (cs &CocoaState) primary_height() f64 {
	screens :: cs.send(cs.class_of('NSScreen'), cs.sel('screens'))
	if cs.get_u64(screens, cs.sel('count')) == u64(0) {
		return 0.0
	}
	return cs.rect_of(cs.send_u64(screens, cs.sel('objectAtIndex:'), 0), 'frame').h
}

fn cocoa_window_handle(cs &CocoaState, slot_index int) Window {
	return Window{
		id: (u32(cs.windows[slot_index].generation) << u32(16)) | u32(slot_index + 1)
	}
}

// make_window opens a Cocoa window with a content area of `desc.width` x `desc.height` pixels.
pub fn (c &Context) make_window(desc WindowDesc) !Window {
	if !c.valid {
		return error('gfx: make_window called on an invalid context'@error)
	}
	if desc.width <= 0 || desc.height <= 0 {
		return error('gfx: make_window needs positive dimensions, got ${desc.width}x${desc.height}'@error)
	}
	check_window_icons(desc.icons)!
	cs := c.cocoa_state()!
	for i := 0; i < cs.windows.len; i++ {
		if cs.windows[i].state == .free {
			if cs.windows[i].generation == u16(0) {
				cs.windows[i].generation = u16(1)
			}
			pool :: cs.pool_push()
			c.cocoa_open_window(cs, i, desc) or {
				c.cocoa_destroy_window(cs, i)
				cs.pool_pop(pool)
				return err
			}
			cs.pool_pop(pool)
			cs.windows[i].state = .alive
			return cocoa_window_handle(cs, i)
		}
	}
	return error('gfx: window pool exhausted (${cs.windows.len} slots, tweak with `-d gfx_max_windows=N`)'@error)
}

fn (c &Context) cocoa_open_window(cs &CocoaState, slot_index int, desc WindowDesc) ! {
	slot := &cs.windows[slot_index]
	slot.image = c.make_image(width: desc.width, height: desc.height, sample_count: desc.sample_count)!
	slot.width = desc.width
	slot.height = desc.height
	slot.is_decorated = desc.is_decorated
	slot.is_vsync = desc.is_vsync
	slot.is_focused = false
	slot.should_close = false
	window :: cs.send(cs.send(cs.window_class, cs.sel('alloc')), cs.sel('init'))
	if window == nil {
		return error('gfx: creating an NSWindow failed'@error)
	}
	slot.window = window
	cs.send_u64(window, cs.sel('setStyleMask:'), if desc.is_decorated {
		c_cocoa_style_decorated
	} else {
		c_cocoa_style_borderless
	})

	// `close_window` releases the window
	cs.send_bool(window, cs.sel('setReleasedWhenClosed:'), i8(0))
	cs.send_bool(window, cs.sel('setAcceptsMouseMovedEvents:'), i8(1))
	cs.send_u64(window, cs.sel('setCollectionBehavior:'), c_cocoa_collection_fullscreen_primary)
	cs.send_ptr(window, cs.sel('setDelegate:'), cs.delegate)
	cs.send_ptr(window, cs.sel('setTitle:'), cs.ns_string(if desc.title.len > 0 { desc.title } else { 'W gfx' }))
	slot.scale = cs.get_f64(window, cs.sel('backingScaleFactor'))
	if slot.scale <= 0.0 {
		slot.scale = 1.0
	}
	cs.send_pair(window, cs.sel('setContentSize:'), f64(desc.width) / slot.scale, f64(desc.height) / slot.scale)
	slot.view = cs.send(window, cs.sel('contentView'))
	cs.send_bool(slot.view, cs.sel('setWantsLayer:'), i8(1))
	slot.layer = cs.send(slot.view, cs.sel('layer'))
	cs.send_f64(slot.layer, cs.sel('setContentsScale:'), slot.scale)
	if desc.x != c_window_pos_auto || desc.y != c_window_pos_auto || desc.display.id != u32(0) {
		place_bounds :: c.window_place_bounds(desc)
		x :: window_place_coord(desc.x, place_bounds.x, place_bounds.w, int(f64(desc.width) / slot.scale))
		y :: window_place_coord(desc.y, place_bounds.y, place_bounds.h, int(f64(desc.height) / slot.scale))
		cs.set_content_pos(slot, x, y)
	} else {
		cs.send(window, cs.sel('center'))
	}
	if desc.icons.len > 0 {
		cs.set_app_icon(desc.icons)!
	}
	cs.send_ptr(window, cs.sel('makeKeyAndOrderFront:'), nil)
	cs.read_content_pos(slot)
	if desc.is_fullscreen {
		cs.send_ptr(window, cs.sel('toggleFullScreen:'), nil)
	}
	c.cocoa_pump_events(cs)
}

// set_content_pos moves the window of `slot` so its content area is at screen position (`x`, `y`) in points.
fn (cs &CocoaState) set_content_pos(slot &CocoaSlot, x int, y int) {
	frame :: cs.rect_of(slot.window, 'frame')
	content :: cs.rect_of(slot.view, 'frame')
	// the title bar is the part of the frame above the content view
	title_height :: frame.h - content.h
	cs.send_pair(slot.window, cs.sel('setFrameTopLeftPoint:'), f64(x), cs.primary_height() - f64(y) + title_height)
}

fn (cs &CocoaState) read_content_pos(slot &CocoaSlot) {
	frame :: cs.rect_of(slot.window, 'frame')
	content :: cs.rect_of(slot.view, 'frame')
	// the content view is at the bottom of the frame
	slot.client_x = int(frame.x)
	slot.client_y = int(cs.primary_height() - (frame.y + content.h))
}

fn (c &Context) cocoa_destroy_window(cs &CocoaState, slot_index int) {
	slot := &cs.windows[slot_index]
	if slot.image.id != u32(0) {
		c.destroy_image(slot.image)
		slot.image = Image{
			id: u32(0)
		}
	}
	if slot.window != nil {
		cs.send_ptr(slot.window, cs.sel('setDelegate:'), nil)
		cs.send_ptr(slot.window, cs.sel('orderOut:'), nil)
		cs.send(slot.window, cs.sel('close'))
		cs.send(slot.window, cs.sel('release'))
		slot.window = nil
		slot.view = nil
		slot.layer = nil
	}
	slot.state = .free
	slot.generation++
	if slot.generation == u16(0) {
		slot.generation = u16(1)
	}
}

// close_window destroys `window` and its slot. Stale handles are ignored.
pub fn (c &Context) close_window(window Window) {
	if c.window_state == nil {
		return
	}
	cs := &CocoaState(c.window_state)
	slot_index :: c.window_index(window) or { return }
	pool :: cs.pool_push()
	c.cocoa_destroy_window(cs, slot_index)
	cs.pool_pop(pool)
	cs.events.drop_window(window.id)
}

fn (c &Context) window_index(window Window) !int {
	if c.window_state == nil {
		return error('gfx: no window system connection'@error)
	}
	cs :: &CocoaState(c.window_state)
	slot_index :: int(window.id & u32(0xffff)) - 1
	generation :: u16(window.id >> u32(16))
	if slot_index < 0 || slot_index >= cs.windows.len {
		return error('gfx: invalid window handle'@error)
	}
	if cs.windows[slot_index].state != .alive || cs.windows[slot_index].generation != generation {
		return error('gfx: stale window handle'@error)
	}
	return slot_index
}

fn (c &Context) cocoa_window(window Window) !&CocoaSlot {
	slot_index :: c.window_index(window)!
	cs := &CocoaState(c.window_state)
	return &cs.windows[slot_index]
}

// window_image returns the render target of `window`.
pub fn (c &Context) window_image(window Window) !Image {
	slot :: c.cocoa_window(window)!
	return slot.image
}

// window_should_close returns `true` after the user asked `window` to close.
pub fn (c &Context) window_should_close(window Window) bool {
	slot :: c.cocoa_window(window) or { return true }
	return slot.should_close
}

// present shows the rendered image of `window` as the contents of its layer.
pub fn (c &Context) present(window Window) ! {
	slot := c.cocoa_window(window)!
	cs := &CocoaState(c.window_state)
	image_slot :: c.image_slot(slot.image)!
	width :: slot.width
	height :: slot.height
	if image_slot.pixels == nil {
		c.window_grow_scratch(&cs.readback_scratch, width * height * 4)
	}
	rgba_pixels :: c.window_present_pixels(slot.image, cs.readback_scratch)!
	pool :: cs.pool_push()
	image :: cs.make_cg_image(rgba_pixels, width, height, c_cocoa_image_alpha_none_skip_last)
	if image != nil {
		transaction :: cs.class_of('CATransaction')
		cs.send(transaction, cs.sel('begin'))
		// a new layer contents fades in by default
		cs.send_bool(transaction, cs.sel('setDisableActions:'), i8(1))
		cs.send_ptr(slot.layer, cs.sel('setContents:'), image)
		cs.send(transaction, cs.sel('commit'))
		cs.image_release(image)
	}
	cs.pool_pop(pool)
	c.cocoa_pump_events(cs)
}

// make_cg_image returns a `CGImage` of a copy of `width` x `height` pixels `pixels` with alpha `alpha_info`, or `nil`.
fn (cs &CocoaState) make_cg_image(pixels &u8, width int, height int, alpha_info u32) &void {
	data :: cs.cf_data_create(nil, pixels, isize(width * height * 4))
	if data == nil {
		return nil
	}
	provider :: cs.provider_create(data)
	cs.cf_release(data)
	if provider == nil {
		return nil
	}
	image :: cs.image_create(usize(width), usize(height), 8, 32, usize(width * 4), cs.color_space, alpha_info, provider, nil, i8(0), 0)
	cs.provider_release(provider)
	return image
}

// set_vsync sets the vsync flag of `window`.
// NOTE: `present` does not wait for the display yet
pub fn (c &Context) set_vsync(window Window, is_vsync bool) ! {
	slot := c.cocoa_window(window)!
	slot.is_vsync = is_vsync
}

// is_vsync returns the vsync flag of `window`, or `false` for a stale handle.
pub fn (c &Context) is_vsync(window Window) bool {
	slot :: c.cocoa_window(window) or { return false }
	return slot.is_vsync
}

// start_window_move hands Cocoa an interactive move of `window` with the pointer, call it from a `mouse_down`.
pub fn (c &Context) start_window_move(window Window) ! {
	slot :: c.cocoa_window(window)!
	cs := &CocoaState(c.window_state)
	event :: cs.send(cs.app, cs.sel('currentEvent'))
	if event == nil {
		return error('gfx: start_window_move needs a current mouse event'@error)
	}
	cs.send_ptr(slot.window, cs.sel('performWindowDragWithEvent:'), event)
}

// start_window_resize returns an error, Cocoa has no interactive resize of a program chosen edge.
pub fn (c &Context) start_window_resize(window Window, edge ResizeEdge) ! {
	c.cocoa_window(window)!
	return error('gfx: start_window_resize is not supported on macOS'@error)
}

// set_window_decorated gives `window` a title bar and borders if `is_decorated`, or makes it borderless.
// The content area keeps its size.
pub fn (c &Context) set_window_decorated(window Window, is_decorated bool) ! {
	slot := c.cocoa_window(window)!
	cs := &CocoaState(c.window_state)
	pool :: cs.pool_push()
	cs.send_u64(slot.window, cs.sel('setStyleMask:'), if is_decorated {
		c_cocoa_style_decorated
	} else {
		c_cocoa_style_borderless
	})
	cs.send_pair(slot.window, cs.sel('setContentSize:'), f64(slot.width) / slot.scale, f64(slot.height) / slot.scale)
	cs.pool_pop(pool)
	slot.is_decorated = is_decorated
}

// is_window_decorated returns `true` if `window` has a title bar and borders.
pub fn (c &Context) is_window_decorated(window Window) bool {
	slot :: c.cocoa_window(window) or { return false }
	return slot.is_decorated
}

// set_window_pos moves the content area of `window` to screen position (`x`, `y`).
pub fn (c &Context) set_window_pos(window Window, x int, y int) ! {
	slot := c.cocoa_window(window)!
	cs := &CocoaState(c.window_state)
	pool :: cs.pool_push()
	cs.set_content_pos(slot, x, y)
	cs.read_content_pos(slot)
	cs.pool_pop(pool)
}

// window_x returns the screen x position of the content area of `window`, or `0` for a stale handle.
pub fn (c &Context) window_x(window Window) int {
	slot :: c.cocoa_window(window) or { return 0 }
	return slot.client_x
}

// window_y returns the screen y position of the content area of `window`, or `0` for a stale handle.
pub fn (c &Context) window_y(window Window) int {
	slot :: c.cocoa_window(window) or { return 0 }
	return slot.client_y
}

// window_width returns the current content area width of `window` in pixels.
pub fn (c &Context) window_width(window Window) int {
	slot :: c.cocoa_window(window) or { return 0 }
	return slot.width
}

// window_height returns the current content area height of `window` in pixels.
pub fn (c &Context) window_height(window Window) int {
	slot :: c.cocoa_window(window) or { return 0 }
	return slot.height
}

fn (c &Context) display_infos() []DisplayInfo {
	cs :: c.cocoa_state() or { return []DisplayInfo{} }
	return cs.displays
}

// pointer_display returns the display the pointer is on, or 0 `Display`.
pub fn (c &Context) pointer_display() Display {
	cs :: c.cocoa_state() or { return Display{} }
	pool :: cs.pool_push()
	location :: cs.point_of(cs.class_of('NSEvent'), 'mouseLocation')
	top :: cs.primary_height()
	cs.pool_pop(pool)
	return c.display_at(int(location.x), int(top - location.y))
}

// window_display returns the display containing the center of the content area of `window`, or 0 `Display`.
pub fn (c &Context) window_display(window Window) Display {
	slot :: c.cocoa_window(window) or { return Display{} }
	return c.display_at(slot.client_x + int(f64(slot.width) / slot.scale / 2.0), slot.client_y + int(f64(slot.height) / slot.scale / 2.0))
}

fn (cs &CocoaState) read_displays() []DisplayInfo {
	infos := []DisplayInfo{@allocator: cs.context.allocator}
	pool :: cs.pool_push()
	screens :: cs.send(cs.class_of('NSScreen'), cs.sel('screens'))
	screen_count :: int(cs.get_u64(screens, cs.sel('count')))
	top := 0.0
	for i := 0; i < screen_count; i++ {
		screen :: cs.send_u64(screens, cs.sel('objectAtIndex:'), u64(i))
		frame :: cs.rect_of(screen, 'frame')
		if i == 0 {
			top = frame.h
		}
		visible :: cs.rect_of(screen, 'visibleFrame')
		scale :: cs.get_f64(screen, cs.sel('backingScaleFactor'))
		info := DisplayInfo{
			bounds:        cocoa_flip_rect(frame, top)
			usable_bounds: cocoa_flip_rect(visible, top)
			pixel_width:   int(frame.w * scale)
			pixel_height:  int(frame.h * scale)
			scale:         f32(scale)
			is_primary:    i == 0
		}
		description :: cs.send(screen, cs.sel('deviceDescription'))
		number :: cs.send_ptr(description, cs.sel('objectForKey:'), cs.ns_string('NSScreenNumber'))
		info.display = cs.display_by_number(u32(cs.get_u64(number, cs.sel('unsignedIntValue')) & u64(0xffffffff)))
		if (cs.get_u64_of_ptr(screen, cs.sel('respondsToSelector:'), cs.sel('localizedName')) & u64(0xff)) != u64(0) {
			name :: &u8(cs.send(cs.send(screen, cs.sel('localizedName')), cs.sel('UTF8String')))
			if name != nil {
				name_len := 0
				for name_len < c_display_name_max && name[name_len] != u8(0) {
					name_len++
				}
				info.set_name(name, name_len)
			}
		}
		infos << info
	}
	cs.pool_pop(pool)
	return infos
}

// cocoa_flip_rect returns `rect` with a top left origin, `top` is the height of the primary display.
fn cocoa_flip_rect(rect CocoaRect, top f64) Rect {
	return Rect{
		x: int(rect.x)
		y: int(top - (rect.y + rect.h))
		w: int(rect.w)
		h: int(rect.h)
	}
}

// display_by_number returns the display of `NSScreenNumber` `number`, the same while the display is connected.
fn (cs &CocoaState) display_by_number(number u32) Display {
	for i, known in cs.display_numbers {
		if known == number {
			return Display{
				id: u32(i + 1)
			}
		}
	}
	cs.display_numbers << number
	return Display{
		id: u32(cs.display_numbers.len)
	}
}

// set_window_title sets the title of `window`.
pub fn (c &Context) set_window_title(window Window, title string) ! {
	slot :: c.cocoa_window(window)!
	cs := &CocoaState(c.window_state)
	pool :: cs.pool_push()
	cs.send_ptr(slot.window, cs.sel('setTitle:'), cs.ns_string(title))
	cs.pool_pop(pool)
}

// set_window_icon sets the Dock icon of the program to the largest icon in `icons`, macOS windows have no icons.
// An empty `icons` gives the program the default icon.
pub fn (c &Context) set_window_icon(window Window, icons []WindowIcon) ! {
	c.cocoa_window(window)!
	check_window_icons(icons)!
	cs := &CocoaState(c.window_state)
	pool :: cs.pool_push()
	cs.set_app_icon(icons) or {
		cs.pool_pop(pool)
		return err
	}
	cs.pool_pop(pool)
}

// set_app_icon sets the Dock icon to the largest icon in `icons`, or the default icon if `icons` is empty.
fn (cs &CocoaState) set_app_icon(icons []WindowIcon) ! {
	if icons.len == 0 {
		cs.send_ptr(cs.app, cs.sel('setApplicationIconImage:'), nil)
		return
	}
	icon :: icons[largest_window_icon(icons)]
	image :: cs.make_cg_image(&u8(icon.pixels.data), icon.width, icon.height, c_cocoa_image_alpha_last)
	if image == nil {
		return error('gfx: CGImageCreate of the window icon failed'@error)
	}
	ns_image :: cs.send(cs.class_of('NSImage'), cs.sel('alloc'))
	cs.send_ptr_pair(ns_image, cs.sel('initWithCGImage:size:'), image, f64(icon.width), f64(icon.height))
	cs.send_ptr(cs.app, cs.sel('setApplicationIconImage:'), ns_image)
	cs.send(ns_image, cs.sel('release'))
	cs.image_release(image)
}

// set_window_fullscreen moves `window` to a fullscreen space of its display if `is_fullscreen`, or back.
// A `resize` event follows once the animation ends.
pub fn (c &Context) set_window_fullscreen(window Window, is_fullscreen bool) ! {
	slot :: c.cocoa_window(window)!
	if c.is_window_fullscreen(window) != is_fullscreen {
		cs := &CocoaState(c.window_state)
		cs.send_ptr(slot.window, cs.sel('toggleFullScreen:'), nil)
	}
}

// is_window_fullscreen returns `true` if `window` is in a fullscreen space.
pub fn (c &Context) is_window_fullscreen(window Window) bool {
	slot :: c.cocoa_window(window) or { return false }
	cs := &CocoaState(c.window_state)
	return (cs.get_u64(slot.window, cs.sel('styleMask')) & c_cocoa_style_fullscreen) != u64(0)
}

fn (c &Context) window_events(window Window) !&input.Input {
	c.cocoa_window(window)!
	return (&CocoaState(c.window_state)).events
}

// poll_event pops the next pending event into `event`, handling the pending Cocoa events first if none is queued.
pub fn (c &Context) poll_event(event &input.Event) bool {
	if c.window_state == nil {
		return false
	}
	cs := &CocoaState(c.window_state)
	if cs.events.pending() == 0 {
		c.cocoa_pump_events(cs)
		infos :: cs.read_displays()
		queue_display_events(cs.events, cs.displays, infos)
		cs.displays.free()
		cs.displays = infos
	}
	return c.window_poll(cs.events, event)
}

fn (c &Context) cocoa_pump_events(cs &CocoaState) {
	pool :: cs.pool_push()
	selector :: cs.sel('nextEventMatchingMask:untilDate:inMode:dequeue:')
	for {
		event :: cs.next_event(cs.app, selector, c_cocoa_event_mask_any, cs.distant_past, cs.run_loop_mode, i8(1))
		if event == nil {
			break
		}
		if cs.queue_ns_event(event) {
			cs.send_ptr(cs.app, cs.sel('sendEvent:'), event)
		}
	}
	cs.send(cs.app, cs.sel('updateWindows'))
	for i := 0; i < cs.windows.len; i++ {
		if cs.windows[i].state == .alive {
			c.cocoa_check_window(cs, i)
		}
	}
	cs.pool_pop(pool)
}

// cocoa_check_window queues `resize`, `focus_in` and `focus_out` events of changes of window `slot_index`.
fn (c &Context) cocoa_check_window(cs &CocoaState, slot_index int) {
	slot := &cs.windows[slot_index]
	scale := cs.get_f64(slot.window, cs.sel('backingScaleFactor'))
	if scale <= 0.0 {
		scale = 1.0
	}
	bounds :: cs.rect_of(slot.view, 'bounds')
	width :: int(bounds.w * scale + 0.5)
	height :: int(bounds.h * scale + 0.5)
	if scale != slot.scale {
		slot.scale = scale
		cs.send_f64(slot.layer, cs.sel('setContentsScale:'), scale)
	}
	// a minimized window keeps its size
	if width > 0 && height > 0 && (width != slot.width || height != slot.height) {
		c.cocoa_resize_window(cs, slot_index, width, height)
	}
	cs.read_content_pos(slot)
	is_focused :: cs.is_true(slot.window, 'isKeyWindow')
	if is_focused != slot.is_focused {
		slot.is_focused = is_focused
		cs.queue_event(slot_index, if is_focused { .focus_in } else { .focus_out }, 0.0, 0.0, .mouse_none, .key_none, 0)
	}
}

fn (c &Context) cocoa_resize_window(cs &CocoaState, slot_index int, width int, height int) {
	image_slot := c.image_slot(cs.windows[slot_index].image) or { return }
	c.backend_discard_image(image_slot)
	image_slot.desc.width = width
	image_slot.desc.height = height
	c.backend_make_image(image_slot) or { return }
	cs.windows[slot_index].width = width
	cs.windows[slot_index].height = height
	cs.queue_event(slot_index, .resize, f32(width), f32(height), .mouse_none, .key_none, 0)
}

// queue_ns_event queues the events of `NSEvent` `event` and returns `true` if Cocoa handles it too.
fn (cs &CocoaState) queue_ns_event(event &void) bool {
	event_type :: cs.get_u64(event, cs.sel('type'))
	slot_index :: cs.slot_index_of(cs.send(event, cs.sel('window')))
	if slot_index < 0 {
		return true
	}
	slot :: &cs.windows[slot_index]
	if event_type == c_cocoa_event_key_down || event_type == c_cocoa_event_key_up {
		key_code :: int(cs.get_u64(event, cs.sel('keyCode')) & u64(0xffff))
		cs.events.push(input.Event{
			type:      if event_type == c_cocoa_event_key_down { .key_down } else { .key_up }
			window:    cocoa_window_handle(cs, slot_index).id
			key:       input.key_from_mac_keycode(key_code)
			is_repeat: event_type == c_cocoa_event_key_down && cs.is_true(event, 'isARepeat')
		})

		// a key without a responder beeps, gfx windows have no text views
		return false
	}
	if event_type == c_cocoa_event_flags_changed {
		key_code :: int(cs.get_u64(event, cs.sel('keyCode')) & u64(0xffff))
		flag :: cocoa_modifier_flag(key_code)
		if flag != u64(0) {
			is_down :: (cs.get_u64(event, cs.sel('modifierFlags')) & flag) != u64(0)
			cs.queue_event(slot_index, if is_down { .key_down } else { .key_up }, 0.0, 0.0, .mouse_none, input.key_from_mac_keycode(key_code), 0)
		}
		return true
	}
	if event_type == c_cocoa_event_scroll_wheel {
		steps_x := cs.get_f64(event, cs.sel('scrollingDeltaX'))
		steps_y := cs.get_f64(event, cs.sel('scrollingDeltaY'))
		if cs.is_true(event, 'hasPreciseScrollingDeltas') {
			steps_x /= c_cocoa_scroll_pixels_per_step
			steps_y /= c_cocoa_scroll_pixels_per_step
		}
		cs.queue_event(slot_index, .scroll, f32(steps_x), f32(steps_y), .mouse_none, .key_none, 0)
		return true
	}
	event_kind := input.EventType.none
	button := input.MouseButton.mouse_none
	if event_type == c_cocoa_event_mouse_moved || event_type == c_cocoa_event_left_dragged
		|| event_type == c_cocoa_event_right_dragged || event_type == c_cocoa_event_other_dragged {
		event_kind = .mouse_move
	} else if event_type == c_cocoa_event_left_down || event_type == c_cocoa_event_left_up {
		event_kind = if event_type == c_cocoa_event_left_down { .mouse_down } else { .mouse_up }
		button = .mouse_left
	} else if event_type == c_cocoa_event_right_down || event_type == c_cocoa_event_right_up {
		event_kind = if event_type == c_cocoa_event_right_down { .mouse_down } else { .mouse_up }
		button = .mouse_right
	} else if event_type == c_cocoa_event_other_down || event_type == c_cocoa_event_other_up {
		event_kind = if event_type == c_cocoa_event_other_down { .mouse_down } else { .mouse_up }
		button = cocoa_other_button(int(cs.get_u64(event, cs.sel('buttonNumber'))))
	}
	if event_kind != .none {
		// window coordinates have the origin at the bottom left of the content view
		location :: cs.point_of(event, 'locationInWindow')
		x :: f32(location.x * slot.scale)
		y :: f32(f64(slot.height) - location.y * slot.scale)
		cs.queue_event(slot_index, event_kind, x, y, button, .key_none, 0)
	}
	return true
}

fn cocoa_modifier_flag(key_code int) u64 {
	return match key_code {
		56, 60 { c_cocoa_flag_shift }
		59, 62 { c_cocoa_flag_control }
		58, 61 { c_cocoa_flag_option }
		54, 55 { c_cocoa_flag_command }
		57 { c_cocoa_flag_caps_lock }
		else { u64(0) }
	}
}

fn cocoa_other_button(number int) input.MouseButton {
	return match number {
		3 { .mouse_x1 }
		4 { .mouse_x2 }
		else { .mouse_middle }
	}
}

fn (cs &CocoaState) slot_index_of(window &void) int {
	if window == nil {
		return -1
	}
	for i := 0; i < cs.windows.len; i++ {
		if cs.windows[i].state == .alive && cs.windows[i].window == window {
			return i
		}
	}
	return -1
}

fn (cs &CocoaState) queue_event(slot_index int, event_type input.EventType, x f32, y f32, button input.MouseButton, key input.Key, num int) {
	cs.events.push(input.Event{
		type:   event_type
		window: cocoa_window_handle(cs, slot_index).id
		x:      x
		y:      y
		button: button
		key:    key
		num:    num
	})
}
