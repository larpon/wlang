// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import os.input

kernel32 :: $system_library 'kernel32'
user32 :: $system_library 'user32'
gdi32 :: $system_library 'gdi32'
dwmapi :: $system_library 'dwmapi'
shcore :: $system_library 'shcore'
shell32 :: $system_library 'shell32'

$c kernel32 {
	#define WIN32_LEAN_AND_MEAN
	#include <windows.h>
	$flag .ld -lkernel32
}

$c user32 {
	#include <windows.h>
	$flag .ld -luser32
}

$c gdi32 {
	#include <windows.h>
	$flag .ld -lgdi32
}

$c dwmapi {
	#include <dwmapi.h>
	$flag .ld -ldwmapi
}

$c shcore {
	#include <shellscalingapi.h>
	$flag .ld -lshcore
}

$c shell32 {
	#include <windows.h>
	#include <shellapi.h>
	$flag .ld -lshell32
}

@[foreign: user32; typedef; size: 16]
struct RECT {
	left   i32
	top    i32
	right  i32
	bottom i32
}

@[foreign: user32; typedef; size: 8]
struct POINT {
	x i32
	y i32
}

@[foreign: user32; typedef; size: 48]
struct MSG {
	hwnd    &void
	message u32
	wParam  u64
	lParam  i64
	time    u32
	pt      POINT
}

@[foreign: user32; typedef; size: 80]
struct WNDCLASSEXW {
	cbSize        u32
	style         u32
	lpfnWndProc   &void
	cbClsExtra    i32
	cbWndExtra    i32
	hInstance     &void
	hIcon         &void
	hCursor       &void
	hbrBackground &void
	lpszMenuName  &u16
	lpszClassName &u16
	hIconSm       &void
}

@[foreign: user32; typedef; size: 32]
struct ICONINFO {
	fIcon    i32
	xHotspot u32
	yHotspot u32
	hbmMask  &void
	hbmColor &void
}

@[foreign: user32; typedef; size: 104]
struct MONITORINFOEXW {
	cbSize    u32
	rcMonitor RECT
	rcWork    RECT
	dwFlags   u32
	szDevice  [32]u16
}

@[foreign: gdi32; typedef; size: 40]
struct BITMAPINFOHEADER {
	biSize          u32
	biWidth         i32
	biHeight        i32
	biPlanes        u16
	biBitCount      u16
	biCompression   u32
	biSizeImage     u32
	biXPelsPerMeter i32
	biYPelsPerMeter i32
	biClrUsed       u32
	biClrImportant  u32
}

fn GetModuleHandleW(name &u16) &void $foreign kernel32
fn RegisterClassExW(class &WNDCLASSEXW) u16 $foreign user32
fn UnregisterClassW(class_name &u16, instance &void) int $foreign user32
fn CreateWindowExW(ex_style u32, class_name &u16, title &u16, style u32, x i32, y i32, width i32, height i32, parent &void, menu &void, instance &void, param &void) &void $foreign user32
fn DestroyWindow(hwnd &void) int $foreign user32
fn ShowWindow(hwnd &void, command i32) int $foreign user32
fn DefWindowProcW(hwnd &void, message u32, w_param u64, l_param i64) i64 $foreign user32
fn PeekMessageW(msg &MSG, hwnd &void, filter_min u32, filter_max u32, remove u32) int $foreign user32
fn TranslateMessage(msg &MSG) int $foreign user32
fn DispatchMessageW(msg &MSG) i64 $foreign user32
fn SendMessageW(hwnd &void, message u32, w_param u64, l_param i64) i64 $foreign user32
fn GetWindowLongPtrW(hwnd &void, index i32) i64 $foreign user32
fn SetWindowLongPtrW(hwnd &void, index i32, value i64) i64 $foreign user32
fn SetWindowPos(hwnd &void, insert_after &void, x i32, y i32, width i32, height i32, flags u32) int $foreign user32
fn AdjustWindowRectEx(rect &RECT, style u32, has_menu int, ex_style u32) int $foreign user32
fn GetClientRect(hwnd &void, rect &RECT) int $foreign user32
fn ClientToScreen(hwnd &void, point &POINT) int $foreign user32
fn ScreenToClient(hwnd &void, point &POINT) int $foreign user32
fn GetCursorPos(point &POINT) int $foreign user32
fn SetCapture(hwnd &void) &void $foreign user32
fn ReleaseCapture() int $foreign user32
fn LoadCursorW(instance &void, name &u16) &void $foreign user32
fn GetDC(hwnd &void) &void $foreign user32
fn ReleaseDC(hwnd &void, hdc &void) int $foreign user32
fn EnumDisplayMonitors(hdc &void, clip &RECT, callback &void, data i64) int $foreign user32
fn GetMonitorInfoW(monitor &void, info &MONITORINFOEXW) int $foreign user32
fn GetPointerType(pointer_id u32, pointer_type &u32) int $foreign user32
fn SetProcessDpiAwarenessContext(dpi_context &void) int $foreign user32
fn SetDIBitsToDevice(hdc &void, x i32, y i32, width u32, height u32, src_x i32, src_y i32, start_line u32, line_count u32, bits &void, info &BITMAPINFOHEADER, usage u32) i32 $foreign gdi32
fn DwmFlush() i32 $foreign dwmapi
fn GetDpiForMonitor(monitor &void, dpi_type i32, dpi_x &u32, dpi_y &u32) i32 $foreign shcore
fn SetWindowTextW(hwnd &void, text &u16) int $foreign user32
fn GetSystemMetrics(index i32) i32 $foreign user32
fn CreateIconIndirect(info &ICONINFO) &void $foreign user32
fn DestroyIcon(icon &void) int $foreign user32
fn MonitorFromWindow(hwnd &void, flags u32) &void $foreign user32
fn CreateDIBSection(hdc &void, info &BITMAPINFOHEADER, usage u32, bits &&void, section &void, offset u32) &void $foreign gdi32
fn CreateBitmap(width i32, height i32, planes u32, bit_count u32, bits &void) &void $foreign gdi32
fn DeleteObject(object &void) int $foreign gdi32
fn DragAcceptFiles(hwnd &void, is_accept int) $foreign shell32
fn DragQueryFileW(drop &void, index u32, file &u16, file_len u32) u32 $foreign shell32
fn DragQueryPoint(drop &void, point &POINT) int $foreign shell32
fn DragFinish(drop &void) $foreign shell32

// window messages
c_win_wm_move :: u32(0x0003)
c_win_wm_size :: u32(0x0005)
c_win_wm_setfocus :: u32(0x0007)
c_win_wm_killfocus :: u32(0x0008)
c_win_wm_close :: u32(0x0010)
c_win_wm_erasebkgnd :: u32(0x0014)
c_win_wm_settingchange :: u32(0x001A)
c_win_wm_displaychange :: u32(0x007E)
c_win_wm_nclbuttondown :: u32(0x00A1)
c_win_wm_keydown :: u32(0x0100)
c_win_wm_keyup :: u32(0x0101)
c_win_wm_syskeydown :: u32(0x0104)
c_win_wm_syskeyup :: u32(0x0105)
c_win_wm_mousemove :: u32(0x0200)
c_win_wm_lbuttondown :: u32(0x0201)
c_win_wm_lbuttonup :: u32(0x0202)
c_win_wm_rbuttondown :: u32(0x0204)
c_win_wm_rbuttonup :: u32(0x0205)
c_win_wm_mbuttondown :: u32(0x0207)
c_win_wm_mbuttonup :: u32(0x0208)
c_win_wm_mousewheel :: u32(0x020A)
c_win_wm_xbuttondown :: u32(0x020B)
c_win_wm_xbuttonup :: u32(0x020C)
c_win_wm_mousehwheel :: u32(0x020E)
c_win_wm_pointerupdate :: u32(0x0245)
c_win_wm_pointerdown :: u32(0x0246)
c_win_wm_pointerup :: u32(0x0247)
c_win_wm_dpichanged :: u32(0x02E0)
c_win_wm_seticon :: u32(0x0080)
c_win_wm_dropfiles :: u32(0x0233)
c_win_icon_small :: u64(0)
c_win_icon_big :: u64(1)
c_win_sm_cxicon :: i32(11)
c_win_sm_cxsmicon :: i32(49)
c_win_monitor_defaulttonearest :: u32(2)

c_win_ws_overlappedwindow :: u32(0x00CF0000) // title bar, borders and system menu
c_win_ws_popup :: u32(0x80000000) // borderless
c_win_ws_visible :: u32(0x10000000)
c_win_cs_owndc :: u32(0x0020)
c_win_cw_usedefault :: i32(-2147483648) // window system picks the position
c_win_gwl_style :: i32(-16)
c_win_gwlp_userdata :: i32(-21)
c_win_sw_show :: i32(5)
c_win_pm_remove :: u32(1)
c_win_swp_nosize :: u32(0x0001)
c_win_swp_nozorder :: u32(0x0004)
c_win_swp_noactivate :: u32(0x0010)
c_win_swp_framechanged :: u32(0x0020)
c_win_spi_setworkarea :: u64(0x002F)
c_win_monitorinfof_primary :: u32(1)
c_win_mdt_effective_dpi :: i32(0)
c_win_pt_touch :: u32(2) // `GetPointerType` of touch pointers
c_win_htcaption :: u64(2)
c_win_idc_arrow :: usize(32512)
c_win_dpi_awareness_per_monitor_v2 :: isize(-4)
c_win_class_name :: 'W gfx'

// WinSlot is one preallocated Win32 window pool entry.
struct WinSlot {
	generation    u16
	state         ResourceState
	width         int
	height        int
	image         Image
	hwnd          &void
	client_x      int // screen position of the client area
	client_y      int
	style         u32
	is_decorated  bool
	is_vsync      bool
	big_icon      &void // HICON of `WM_SETICON`, `nil` if none
	small_icon    &void
	is_fullscreen bool
	windowed      Rect // client area before fullscreen
	should_close  bool
	surface       &void // GPU presentation, `VkWindowSwapchain` of the vulkan or `WGPUWindowSurface` of the webgpu backend
}

// WinState is the per `Context` state of the Win32 window backend.
struct WinState {
	context            &Context
	instance           &void
	class_name         &u16
	events             &input.Input
	windows            []WinSlot
	displays           []DisplayInfo
	display_names      []DisplayInfo // names of all displays seen, the index + 1 is the display id
	are_displays_stale bool // a display or work area change arrived, `poll_event` reads the displays again
	readback_scratch   []u8
	bgra_scratch       []u8
}

// WinMonitorReader collects the displays of `EnumDisplayMonitors`.
struct WinMonitorReader {
	win   &WinState
	infos []DisplayInfo
}

fn (c &Context) window_shutdown() {
	if c.window_state == nil {
		return
	}
	win := &WinState(c.window_state)
	for i := 0; i < win.windows.len; i++ {
		if win.windows[i].state == .alive {
			c.win_destroy_window(win, i)
		}
	}
	UnregisterClassW(win.class_name, win.instance)
	c.allocator.free(win.class_name)
	if win.readback_scratch.len > 0 {
		win.readback_scratch.free()
	}
	if win.bgra_scratch.len > 0 {
		win.bgra_scratch.free()
	}
	win.events.free()
	win.windows.free()
	win.displays.free()
	win.display_names.free()
	c.allocator.free(win)
	c.window_state = nil
}

// win_state returns the window system state, registering the window class on first use.
fn (c &Context) win_state() !&WinState {
	if c.window_state != nil {
		return &WinState(c.window_state)
	}
	// window sizes and positions are pixels on all displays
	SetProcessDpiAwarenessContext(&void(c_win_dpi_awareness_per_monitor_v2))
	instance :: GetModuleHandleW(nil)
	class_name :: c_win_class_name.to_wide(allocator: c.allocator)
	class := WNDCLASSEXW{
		cbSize:        u32($sizeof(WNDCLASSEXW))
		style:         c_win_cs_owndc
		lpfnWndProc:   &void(win_window_proc)
		hInstance:     instance
		hCursor:       LoadCursorW(nil, &u16(&void(c_win_idc_arrow)))
		lpszClassName: class_name
	}
	if RegisterClassExW(&class) == u16(0) {
		c.allocator.free(class_name)
		return error('gfx: RegisterClassExW failed'@error)
	}
	win := &WinState{
		context:       c
		instance:      instance
		class_name:    class_name
		events:        input.new(event_queue_size: c_event_queue_capacity, allocator: c.allocator)!
		windows:       []WinSlot{len: c_max_windows, @allocator: c.allocator}
		displays:      []DisplayInfo{@allocator: c.allocator}
		display_names: []DisplayInfo{@allocator: c.allocator}
		@allocator:    c.allocator
	}
	c.window_state = win
	win.displays.free()
	win.displays = c.win_read_displays(win)
	return win
}

fn win_window_handle(win &WinState, slot_index int) Window {
	return Window{
		id: (u32(win.windows[slot_index].generation) << u32(16)) | u32(slot_index + 1)
	}
}

// make_window opens a Win32 window with a client area of `desc.width` x `desc.height`.
pub fn (c &Context) make_window(desc WindowDesc) !Window {
	if !c.valid {
		return error('gfx: make_window called on an invalid context'@error)
	}
	if desc.width <= 0 || desc.height <= 0 {
		return error('gfx: make_window needs positive dimensions, got ${desc.width}x${desc.height}'@error)
	}
	check_window_icons(desc.icons)!
	win := c.win_state()!
	for i := 0; i < win.windows.len; i++ {
		if win.windows[i].state == .free {
			// the messages of window creation already carry the handle
			if win.windows[i].generation == u16(0) {
				win.windows[i].generation = u16(1)
			}
			c.win_open_window(win, i, desc) or {
				c.win_destroy_window(win, i)
				return err
			}
			win.windows[i].state = .alive
			return win_window_handle(win, i)
		}
	}
	return error('gfx: window pool exhausted (${win.windows.len} slots, tweak with `-d gfx_max_windows=N`)'@error)
}

fn (c &Context) win_open_window(win &WinState, slot_index int, desc WindowDesc) ! {
	window := &win.windows[slot_index]
	window.image = c.make_image(width: desc.width, height: desc.height, sample_count: desc.sample_count)!
	window.width = desc.width
	window.height = desc.height
	window.is_decorated = desc.is_decorated
	window.is_vsync = desc.is_vsync
	window.should_close = false
	window.style = if desc.is_decorated { c_win_ws_overlappedwindow } else { c_win_ws_popup }
	outer :: win_outer_rect(window.style, 0, 0, desc.width, desc.height)
	outer_x := c_win_cw_usedefault
	outer_y := c_win_cw_usedefault
	// like Wayland compositors, Windows places a window itself on the display of the pointer or focus
	if desc.x != c_window_pos_auto || desc.y != c_window_pos_auto || desc.display.id != u32(0) {
		place_bounds :: c.window_place_bounds(desc)
		outer_x = i32(window_place_coord(desc.x, place_bounds.x, place_bounds.w, desc.width)) + outer.left
		outer_y = i32(window_place_coord(desc.y, place_bounds.y, place_bounds.h, desc.height)) + outer.top
	}
	title :: (if desc.title.len > 0 { desc.title } else { 'W gfx' }).to_wide(allocator: c.allocator)
	hwnd :: CreateWindowExW(0, win.class_name, title, window.style, outer_x, outer_y, outer.right - outer.left, outer.bottom - outer.top, nil, nil, win.instance, nil)
	c.allocator.free(title)
	if hwnd == nil {
		return error('gfx: CreateWindowExW failed'@error)
	}
	window.hwnd = hwnd
	window.is_fullscreen = false
	SetWindowLongPtrW(hwnd, c_win_gwlp_userdata, i64(usize(&void(win))))
	DragAcceptFiles(hwnd, 1)
	if desc.icons.len > 0 {
		win_set_icons(window, desc.icons)!
	}
	ShowWindow(hwnd, c_win_sw_show)
	c.win_attach_presentation(win, window)
	win.read_client_pos(slot_index)
	if desc.is_fullscreen {
		c.win_set_fullscreen(window, true)
	}
	c.win_pump_messages()
}

// win_attach_presentation gives `window` the GPU presentation of the vulkan and webgpu backends. A window the driver
// can not present to shows CPU copies of its frames, like with the other backends.
fn (c &Context) win_attach_presentation(win &WinState, window &WinSlot) {
	$if @d.gfx_backend && @d.gfx_backend == 'vulkan' {
		window.surface = c.vk_make_window_swapchain(win.instance, window.hwnd, window.width, window.height, window.is_vsync) or {
			vk_trace('gfx: the window presents CPU copies: ${err.msg()}'@temp)
			nil
		}
	} $else $if @d.gfx_backend && @d.gfx_backend == 'webgpu' {
		window.surface = c.wgpu_make_window_surface(win.instance, window.hwnd, window.is_vsync) or { nil }
	}
}

fn (c &Context) win_detach_presentation(window &WinSlot) {
	if window.surface == nil {
		return
	}
	$if @d.gfx_backend && @d.gfx_backend == 'vulkan' {
		c.vk_discard_window_swapchain(window.surface)
	} $else $if @d.gfx_backend && @d.gfx_backend == 'webgpu' {
		c.wgpu_discard_window_surface(window.surface)
	}
	window.surface = nil
}

// win_outer_rect returns the window rect of a client area of `width` x `height` at (`x`, `y`) with window style `style`.
fn win_outer_rect(style u32, x int, y int, width int, height int) RECT {
	rect := RECT{
		left:   i32(x)
		top:    i32(y)
		right:  i32(x + width)
		bottom: i32(y + height)
	}
	AdjustWindowRectEx(&rect, style, 0, 0)
	return rect
}

// read_client_pos sets the client area position of window `slot_index` from the window system.
fn (win &WinState) read_client_pos(slot_index int) {
	point := POINT{}
	ClientToScreen(win.windows[slot_index].hwnd, &point)
	win.windows[slot_index].client_x = int(point.x)
	win.windows[slot_index].client_y = int(point.y)
}

fn (c &Context) win_destroy_window(win &WinState, slot_index int) {
	window := &win.windows[slot_index]
	if window.image.id != u32(0) {
		c.destroy_image(window.image)
		window.image = Image{
			id: u32(0)
		}
	}
	c.win_detach_presentation(window)
	if window.hwnd != nil {
		SetWindowLongPtrW(window.hwnd, c_win_gwlp_userdata, 0)
		DestroyWindow(window.hwnd)
		window.hwnd = nil
	}
	win_destroy_icons(window)
	window.state = .free
	window.generation++
	if window.generation == u16(0) {
		window.generation = u16(1)
	}
}

// close_window destroys `window` and its slot. Stale handles are ignored.
pub fn (c &Context) close_window(window Window) {
	if c.window_state == nil {
		return
	}
	win := &WinState(c.window_state)
	slot_index :: c.window_index(window) or { return }
	c.win_destroy_window(win, slot_index)
	win.events.drop_window(window.id)
}

fn (c &Context) window_index(window Window) !int {
	if c.window_state == nil {
		return error('gfx: no window system connection'@error)
	}
	win :: &WinState(c.window_state)
	slot_index :: int(window.id & u32(0xffff)) - 1
	generation :: u16(window.id >> u32(16))
	if slot_index < 0 || slot_index >= win.windows.len {
		return error('gfx: invalid window handle'@error)
	}
	if win.windows[slot_index].state != .alive || win.windows[slot_index].generation != generation {
		return error('gfx: stale window handle'@error)
	}
	return slot_index
}

fn (c &Context) win_window(window Window) !&WinSlot {
	slot_index :: c.window_index(window)!
	win := &WinState(c.window_state)
	return &win.windows[slot_index]
}

// window_image returns the render target of `window`.
pub fn (c &Context) window_image(window Window) !Image {
	slot :: c.win_window(window)!
	return slot.image
}

// window_should_close returns `true` after the user asked `window` to close.
pub fn (c &Context) window_should_close(window Window) bool {
	slot :: c.win_window(window) or { return true }
	return slot.should_close
}

// present copies the rendered image of `window` to its client area. The vulkan and webgpu backends copy it into the
// swapchain of the window on the GPU, paced to the display with vsync. The other backends copy it on the CPU, with
// vsync after waiting for the next frame of the desktop compositor.
pub fn (c &Context) present(window Window) ! {
	slot := c.win_window(window)!
	win := &WinState(c.window_state)
	$if @d.gfx_backend && @d.gfx_backend == 'vulkan' {
		if slot.surface != nil {
			c.vk_present_window_swapchain(slot.surface, slot.image, slot.width, slot.height)!
			c.win_pump_messages()
			return
		}
	} $else $if @d.gfx_backend && @d.gfx_backend == 'webgpu' {
		if slot.surface != nil {
			c.wgpu_present_window_surface(slot.surface, slot.image, slot.width, slot.height)!
			c.win_pump_messages()
			return
		}
	}
	if slot.is_vsync {
		DwmFlush()
	}
	image_slot :: c.image_slot(slot.image)!
	width :: slot.width
	height :: slot.height
	if image_slot.pixels == nil {
		c.window_grow_scratch(&win.readback_scratch, width * height * 4)
	}
	rgba_pixels :: c.window_present_pixels(slot.image, win.readback_scratch)!
	c.window_grow_scratch(&win.bgra_scratch, width * height * 4)
	for i := 0; i < width * height * 4; i += 4 {
		win.bgra_scratch[i] = rgba_pixels[i + 2]
		win.bgra_scratch[i + 1] = rgba_pixels[i + 1]
		win.bgra_scratch[i + 2] = rgba_pixels[i]
		win.bgra_scratch[i + 3] = 255
	}
	// a negative height is a top-down DIB
	header := BITMAPINFOHEADER{
		biSize:     u32($sizeof(BITMAPINFOHEADER))
		biWidth:    i32(width)
		biHeight:   i32(-height)
		biPlanes:   u16(1)
		biBitCount: u16(32)
	}
	hdc :: GetDC(slot.hwnd)
	SetDIBitsToDevice(hdc, 0, 0, u32(width), u32(height), 0, 0, 0, u32(height), win.bgra_scratch.data, &header, 0)
	ReleaseDC(slot.hwnd, hdc)
	c.win_pump_messages()
}

// set_vsync turns waiting for the compositor frame in `present` of `window` on or off.
pub fn (c &Context) set_vsync(window Window, is_vsync bool) ! {
	slot := c.win_window(window)!
	slot.is_vsync = is_vsync
	$if @d.gfx_backend && @d.gfx_backend == 'vulkan' {
		if slot.surface != nil {
			c.vk_set_window_swapchain_vsync(slot.surface, is_vsync)
		}
	} $else $if @d.gfx_backend && @d.gfx_backend == 'webgpu' {
		if slot.surface != nil {
			c.wgpu_set_window_surface_vsync(slot.surface, is_vsync)
		}
	}
}

// is_vsync returns `true` if `present` of `window` waits for the compositor frame, or `false` for a stale handle.
pub fn (c &Context) is_vsync(window Window) bool {
	slot :: c.win_window(window) or { return false }
	return slot.is_vsync
}

// start_window_move hands Windows an interactive move of `window` with the pointer. It returns once
// the mouse button is released, call it from a `mouse_down`.
pub fn (c &Context) start_window_move(window Window) ! {
	slot :: c.win_window(window)!
	ReleaseCapture()
	SendMessageW(slot.hwnd, c_win_wm_nclbuttondown, c_win_htcaption, 0)
}

// start_window_resize hands Windows an interactive resize of `window` pulling `edge`, like `start_window_move`.
pub fn (c &Context) start_window_resize(window Window, edge ResizeEdge) ! {
	slot :: c.win_window(window)!
	ReleaseCapture()
	SendMessageW(slot.hwnd, c_win_wm_nclbuttondown, win_hit_test_code(edge), 0)
}

// win_hit_test_code returns the `WM_NCHITTEST` code of the border at `edge`, or `HTCAPTION`.
fn win_hit_test_code(edge ResizeEdge) u64 {
	return match edge {
		.left { u64(10) }
		.right { u64(11) }
		.top { u64(12) }
		.top_left { u64(13) }
		.top_right { u64(14) }
		.bottom { u64(15) }
		.bottom_left { u64(16) }
		.bottom_right { u64(17) }
		.none { c_win_htcaption }
	}
}

// set_window_decorated gives `window` a title bar and borders if `is_decorated`, or makes it borderless.
// The client area keeps its position and size.
pub fn (c &Context) set_window_decorated(window Window, is_decorated bool) ! {
	slot := c.win_window(window)!
	slot.style = if is_decorated { c_win_ws_overlappedwindow } else { c_win_ws_popup }
	slot.is_decorated = is_decorated
	// a fullscreen window gets the style back on leaving fullscreen
	if slot.is_fullscreen {
		return
	}
	SetWindowLongPtrW(slot.hwnd, c_win_gwl_style, i64(slot.style | c_win_ws_visible))
	slot.is_decorated = is_decorated
	c.win_set_outer_rect(slot, slot.client_x, slot.client_y, c_win_swp_framechanged)
}

// set_window_title sets the title of `window`.
pub fn (c &Context) set_window_title(window Window, title string) ! {
	slot :: c.win_window(window)!
	wide_title :: title.to_wide(allocator: c.allocator)
	SetWindowTextW(slot.hwnd, wide_title)
	c.allocator.free(wide_title)
}

// set_window_icon sets the big and small icon of `window` to the sizes in `icons` closest to the system icon sizes,
// an empty `icons` gives it the default icon.
pub fn (c &Context) set_window_icon(window Window, icons []WindowIcon) ! {
	slot := c.win_window(window)!
	check_window_icons(icons)!
	win_set_icons(slot, icons)!
}

// win_set_icons sends `WM_SETICON` of the icons in `icons` closest to the system icon sizes to the window of `slot`.
fn win_set_icons(slot &WinSlot, icons []WindowIcon) ! {
	old_big_icon :: slot.big_icon
	old_small_icon :: slot.small_icon
	slot.big_icon = nil
	slot.small_icon = nil
	if icons.len > 0 {
		slot.big_icon = win_create_icon(icons[closest_window_icon(icons, int(GetSystemMetrics(c_win_sm_cxicon)))])
		slot.small_icon = win_create_icon(icons[closest_window_icon(icons, int(GetSystemMetrics(c_win_sm_cxsmicon)))])
		if slot.big_icon == nil || slot.small_icon == nil {
			win_destroy_icons(slot)
			slot.big_icon = old_big_icon
			slot.small_icon = old_small_icon
			return error('gfx: CreateIconIndirect failed'@error)
		}
	}
	SendMessageW(slot.hwnd, c_win_wm_seticon, c_win_icon_big, i64(usize(slot.big_icon)))
	SendMessageW(slot.hwnd, c_win_wm_seticon, c_win_icon_small, i64(usize(slot.small_icon)))
	if old_big_icon != nil {
		DestroyIcon(old_big_icon)
	}
	if old_small_icon != nil {
		DestroyIcon(old_small_icon)
	}
}

fn win_destroy_icons(slot &WinSlot) {
	if slot.big_icon != nil {
		DestroyIcon(slot.big_icon)
		slot.big_icon = nil
	}
	if slot.small_icon != nil {
		DestroyIcon(slot.small_icon)
		slot.small_icon = nil
	}
}

// win_create_icon returns an HICON of `icon`, a 32 bit BGRA bitmap with alpha and an opaque mask, or `nil`.
fn win_create_icon(icon WindowIcon) &void {
	// a negative height is a top-down DIB
	header := BITMAPINFOHEADER{
		biSize:     u32($sizeof(BITMAPINFOHEADER))
		biWidth:    i32(icon.width)
		biHeight:   i32(-icon.height)
		biPlanes:   u16(1)
		biBitCount: u16(32)
	}
	bits := &void(nil)
	color :: CreateDIBSection(nil, &header, 0, &bits, nil, 0)
	if color == nil {
		return nil
	}
	bgra := &u8(bits)
	for i := 0; i < icon.width * icon.height * 4; i += 4 {
		bgra[i] = icon.pixels[i + 2]
		bgra[i + 1] = icon.pixels[i + 1]
		bgra[i + 2] = icon.pixels[i]
		bgra[i + 3] = icon.pixels[i + 3]
	}
	// the 1 bit mask rows are 2 byte aligned, all 0 bits are opaque and the alpha of `color` applies
	mask_bits := []u8{len: (((icon.width + 15) / 16) * 2) * icon.height}
	mask :: CreateBitmap(i32(icon.width), i32(icon.height), 1, 1, mask_bits.data)
	mask_bits.free()
	info := ICONINFO{
		fIcon:    1
		hbmMask:  mask
		hbmColor: color
	}
	hicon :: CreateIconIndirect(&info)
	DeleteObject(color)
	if mask != nil {
		DeleteObject(mask)
	}
	return hicon
}

// set_window_fullscreen makes `window` a borderless window covering its monitor if `is_fullscreen`, or restores its
// style, position and size. A `resize` event follows.
pub fn (c &Context) set_window_fullscreen(window Window, is_fullscreen bool) ! {
	slot := c.win_window(window)!
	c.win_set_fullscreen(slot, is_fullscreen)
}

fn (c &Context) win_set_fullscreen(slot &WinSlot, is_fullscreen bool) {
	if slot.is_fullscreen == is_fullscreen {
		return
	}
	slot.is_fullscreen = is_fullscreen
	if is_fullscreen {
		slot.windowed = Rect{
			x: slot.client_x
			y: slot.client_y
			w: slot.width
			h: slot.height
		}
		monitor_info := MONITORINFOEXW{
			cbSize: u32($sizeof(MONITORINFOEXW))
		}
		GetMonitorInfoW(MonitorFromWindow(slot.hwnd, c_win_monitor_defaulttonearest), &monitor_info)
		bounds :: win_rect(monitor_info.rcMonitor)
		SetWindowLongPtrW(slot.hwnd, c_win_gwl_style, i64(c_win_ws_popup | c_win_ws_visible))
		SetWindowPos(slot.hwnd, nil, i32(bounds.x), i32(bounds.y), i32(bounds.w), i32(bounds.h), c_win_swp_framechanged | c_win_swp_noactivate)
	} else {
		SetWindowLongPtrW(slot.hwnd, c_win_gwl_style, i64(slot.style | c_win_ws_visible))
		outer :: win_outer_rect(slot.style, slot.windowed.x, slot.windowed.y, slot.windowed.w, slot.windowed.h)
		SetWindowPos(slot.hwnd, nil, outer.left, outer.top, outer.right - outer.left, outer.bottom - outer.top, c_win_swp_framechanged | c_win_swp_nozorder | c_win_swp_noactivate)
	}
	c.win_pump_messages()
}

// is_window_fullscreen returns `true` if `window` covers its monitor.
pub fn (c &Context) is_window_fullscreen(window Window) bool {
	slot :: c.win_window(window) or { return false }
	return slot.is_fullscreen
}

// window_events returns the event queue of `window`.
fn (c &Context) window_events(window Window) !&input.Input {
	c.win_window(window)!
	return (&WinState(c.window_state)).events
}

// is_window_decorated returns `true` if `window` has a title bar and borders.
pub fn (c &Context) is_window_decorated(window Window) bool {
	slot :: c.win_window(window) or { return false }
	return slot.is_decorated
}

// set_window_pos moves the client area of `window` to screen position (`x`, `y`).
pub fn (c &Context) set_window_pos(window Window, x int, y int) ! {
	slot := c.win_window(window)!
	c.win_set_outer_rect(slot, x, y, c_win_swp_nosize)
	slot.client_x = x
	slot.client_y = y
}

// win_set_outer_rect places the window of `slot` so its client area is at (`x`, `y`).
fn (c &Context) win_set_outer_rect(slot &WinSlot, x int, y int, flags u32) {
	outer :: win_outer_rect(slot.style, x, y, slot.width, slot.height)
	SetWindowPos(slot.hwnd, nil, outer.left, outer.top, outer.right - outer.left, outer.bottom - outer.top, flags | c_win_swp_nozorder | c_win_swp_noactivate)
	c.win_pump_messages()
}

// window_x returns the screen x position of the client area of `window`, or `0` for a stale handle.
pub fn (c &Context) window_x(window Window) int {
	slot :: c.win_window(window) or { return 0 }
	return slot.client_x
}

// window_y returns the screen y position of the client area of `window`, or `0` for a stale handle.
pub fn (c &Context) window_y(window Window) int {
	slot :: c.win_window(window) or { return 0 }
	return slot.client_y
}

// window_width returns the current client area width of `window` in pixels.
pub fn (c &Context) window_width(window Window) int {
	slot :: c.win_window(window) or { return 0 }
	return slot.width
}

// window_height returns the current client area height of `window` in pixels.
pub fn (c &Context) window_height(window Window) int {
	slot :: c.win_window(window) or { return 0 }
	return slot.height
}

// display_infos returns the displays, the monitors of `EnumDisplayMonitors`. `poll_event` reads them again after a change.
fn (c &Context) display_infos() []DisplayInfo {
	win :: c.win_state() or { return []DisplayInfo{} }
	return win.displays
}

// pointer_display returns the display the pointer is on, or 0 `Display`.
pub fn (c &Context) pointer_display() Display {
	point := POINT{}
	if GetCursorPos(&point) == 0 {
		return Display{}
	}
	return c.display_at(int(point.x), int(point.y))
}

// window_display returns the display containing the center of the client area of `window`, or 0 `Display`.
pub fn (c &Context) window_display(window Window) Display {
	slot :: c.win_window(window) or { return Display{} }
	return c.display_at(slot.client_x + (slot.width / 2), slot.client_y + (slot.height / 2))
}

// win_read_displays returns the monitors of `EnumDisplayMonitors`.
fn (c &Context) win_read_displays(win &WinState) []DisplayInfo {
	reader := WinMonitorReader{
		win:   win
		infos: []DisplayInfo{@allocator: c.allocator}
	}
	EnumDisplayMonitors(nil, nil, &void(win_read_monitor), i64(usize(&void(&reader))))
	return reader.infos
}

// win_read_monitor appends the display of `monitor` to the `WinMonitorReader` at `data`. It is the
// `EnumDisplayMonitors` callback, returning `1` continues the enumeration.
fn win_read_monitor(monitor &void, hdc &void, clip &void, data i64) i32 {
	reader := &WinMonitorReader(&void(usize(data)))
	monitor_info := MONITORINFOEXW{
		cbSize: u32($sizeof(MONITORINFOEXW))
	}
	if GetMonitorInfoW(monitor, &monitor_info) == 0 {
		return 1
	}
	bounds :: win_rect(monitor_info.rcMonitor)
	info := DisplayInfo{
		bounds:        bounds
		usable_bounds: win_rect(monitor_info.rcWork)
		pixel_width:   bounds.w
		pixel_height:  bounds.h
		is_primary:    (monitor_info.dwFlags & c_win_monitorinfof_primary) != u32(0)
	}

	// `szDevice` is `\\.\DISPLAY1`, the name is the part after the prefix
	name_bytes := [c_display_name_max]u8{}
	name_len := 0
	for i := 4; i < 32 && monitor_info.szDevice[i] != u16(0) && name_len < c_display_name_max; i++ {
		name_bytes[name_len] = u8(monitor_info.szDevice[i])
		name_len++
	}
	info.set_name(&name_bytes[0], name_len)
	info.display = reader.win.display_by_name(&info)
	dpi_x := u32(0)
	dpi_y := u32(0)
	if GetDpiForMonitor(monitor, c_win_mdt_effective_dpi, &dpi_x, &dpi_y) == 0 && dpi_x > u32(0) {
		info.scale = f32(dpi_x) / 96.0
	}
	reader.infos << info
	return 1
}

// display_by_name returns the display of the name of `info`, the same while the monitor is connected.
fn (win &WinState) display_by_name(info &DisplayInfo) Display {
	for i, known in win.display_names {
		if known.name() == info.name() {
			return Display{
				id: u32(i + 1)
			}
		}
	}
	win.display_names << *info
	return Display{
		id: u32(win.display_names.len)
	}
}

fn win_rect(rect RECT) Rect {
	return Rect{
		x: int(rect.left)
		y: int(rect.top)
		w: int(rect.right - rect.left)
		h: int(rect.bottom - rect.top)
	}
}

// win_update_displays reads the displays again and queues the events of their changes.
fn (c &Context) win_update_displays(win &WinState) {
	win.are_displays_stale = false
	infos :: c.win_read_displays(win)
	queue_display_events(win.events, win.displays, infos)
	win.displays.free()
	win.displays = infos
}

// win_pump_messages handles all pending messages of the windows of this thread.
fn (c &Context) win_pump_messages() {
	message := MSG{}
	for PeekMessageW(&message, nil, 0, 0, c_win_pm_remove) != 0 {
		TranslateMessage(&message)
		DispatchMessageW(&message)
	}
}

// poll_event pops the next pending event into `event`, handling the pending window messages first.
pub fn (c &Context) poll_event(event &input.Event) bool {
	if c.window_state == nil {
		return false
	}
	win := &WinState(c.window_state)
	c.win_pump_messages()
	if win.are_displays_stale {
		c.win_update_displays(win)
	}
	return c.window_poll(win.events, event)
}

// win_window_proc is the window procedure of all windows. It queues their events.
fn win_window_proc(hwnd &void, message u32, w_param u64, l_param i64) i64 {
	state_value :: GetWindowLongPtrW(hwnd, c_win_gwlp_userdata)
	if state_value == 0 {
		return DefWindowProcW(hwnd, message, w_param, l_param)
	}
	win := &WinState(&void(usize(state_value)))
	slot_index :: win.hwnd_slot_index(hwnd)
	if slot_index < 0 {
		return DefWindowProcW(hwnd, message, w_param, l_param)
	}
	window := &win.windows[slot_index]
	low_x :: f32(win_low_i16(l_param))
	high_y :: f32(win_high_i16(l_param))
	if message == c_win_wm_close {
		window.should_close = true
		win.queue_event(slot_index, .window_close, 0.0, 0.0, .mouse_none, .key_none, 0)
		return 0
	}
	if message == c_win_wm_move {
		window.client_x = win_low_i16(l_param)
		window.client_y = win_high_i16(l_param)
		return 0
	}
	if message == c_win_wm_size {
		width :: int(l_param & 0xffff)
		height :: int((l_param >> 16) & 0xffff)
		// a minimized window has a 0 x 0 client area
		if width > 0 && height > 0 && (width != window.width || height != window.height) {
			win.context.win_resize_window(win, slot_index, width, height)
		}
		return 0
	}
	if message == c_win_wm_erasebkgnd {
		return 1
	}
	if message == c_win_wm_setfocus {
		win.queue_event(slot_index, .focus_in, 0.0, 0.0, .mouse_none, .key_none, 0)
		return 0
	}
	if message == c_win_wm_killfocus {
		win.queue_event(slot_index, .focus_out, 0.0, 0.0, .mouse_none, .key_none, 0)
		return 0
	}
	if message == c_win_wm_keydown || message == c_win_wm_keyup || message == c_win_wm_syskeydown
		|| message == c_win_wm_syskeyup {
		// lParam bits 16-23 are the scan code and bit 24 the extended flag
		scan_code :: int((l_param >> 16) & 0xff)
		is_extended :: ((l_param >> 24) & 1) != 0
		event_type :: if message == c_win_wm_keydown || message == c_win_wm_syskeydown {
			input.EventType.key_down
		} else {
			.key_up
		}

		// lParam bit 30 is the previous key state, set for an auto-repeat
		win.events.push(input.Event{
			type:      event_type
			window:    win_window_handle(win, slot_index).id
			key:       input.key_from_win_scancode(scan_code, is_extended)
			is_repeat: event_type == .key_down && ((l_param >> 30) & 1) != 0
		})

		// system keys go on to `DefWindowProcW`, so Alt+F4 still closes the window
		if message == c_win_wm_syskeydown || message == c_win_wm_syskeyup {
			return DefWindowProcW(hwnd, message, w_param, l_param)
		}
		return 0
	}
	if message == c_win_wm_mousemove {
		win.queue_event(slot_index, .mouse_move, low_x, high_y, .mouse_none, .key_none, 0)
		return 0
	}
	if message == c_win_wm_lbuttondown || message == c_win_wm_rbuttondown || message == c_win_wm_mbuttondown
		|| message == c_win_wm_xbuttondown {
		// capture the mouse, so the button release outside the window arrives
		SetCapture(hwnd)
		win.queue_event(slot_index, .mouse_down, low_x, high_y, win_mouse_button(message, w_param), .key_none, 0)
		return if message == c_win_wm_xbuttondown { 1 } else { 0 }
	}
	if message == c_win_wm_lbuttonup || message == c_win_wm_rbuttonup || message == c_win_wm_mbuttonup
		|| message == c_win_wm_xbuttonup {
		ReleaseCapture()
		win.queue_event(slot_index, .mouse_up, low_x, high_y, win_mouse_button(message, w_param), .key_none, 0)
		return if message == c_win_wm_xbuttonup { 1 } else { 0 }
	}
	if message == c_win_wm_mousewheel || message == c_win_wm_mousehwheel {
		// the high word of wParam is the rotation in multiples of `WHEEL_DELTA`, 120
		steps :: f32(win_high_i16(i64(w_param))) / 120.0
		if message == c_win_wm_mousewheel {
			win.queue_event(slot_index, .scroll, 0.0, steps, .mouse_none, .key_none, 0)
		} else {
			win.queue_event(slot_index, .scroll, steps, 0.0, .mouse_none, .key_none, 0)
		}
		return 0
	}
	if message == c_win_wm_pointerdown || message == c_win_wm_pointerupdate || message == c_win_wm_pointerup {
		pointer_id :: u32(w_param & 0xffff)
		pointer_type := u32(0)
		if GetPointerType(pointer_id, &pointer_type) == 0 || pointer_type != c_win_pt_touch {
			return DefWindowProcW(hwnd, message, w_param, l_param)
		}
		// lParam is the screen position of the touch point
		point := POINT{
			x: i32(win_low_i16(l_param))
			y: i32(win_high_i16(l_param))
		}
		ScreenToClient(hwnd, &point)
		event_type :: if message == c_win_wm_pointerdown {
			input.EventType.touch_down
		} else if message == c_win_wm_pointerup {
			input.EventType.touch_up
		} else {
			input.EventType.touch_move
		}
		win.queue_event(slot_index, event_type, f32(point.x), f32(point.y), .mouse_none, .key_none, int(pointer_id))
		return 0
	}
	if message == c_win_wm_dropfiles {
		win.queue_dropped_files(slot_index, &void(usize(w_param)))
		return 0
	}
	if message == c_win_wm_displaychange || message == c_win_wm_dpichanged {
		win.are_displays_stale = true
		return 0
	}
	if message == c_win_wm_settingchange {
		if w_param == c_win_spi_setworkarea {
			win.are_displays_stale = true
		}
		return DefWindowProcW(hwnd, message, w_param, l_param)
	}
	return DefWindowProcW(hwnd, message, w_param, l_param)
}

// queue_dropped_files queues the files of `WM_DROPFILES` handle `drop` dropped on window `slot_index` and frees it.
fn (win &WinState) queue_dropped_files(slot_index int, drop &void) {
	c :: win.context
	file_count :: int(DragQueryFileW(drop, u32(0xffffffff), nil, 0))
	paths := []string{cap: file_count, @allocator: c.allocator}
	for i := 0; i < file_count; i++ {
		wide_len :: int(DragQueryFileW(drop, u32(i), nil, 0))
		wide_path := []u16{len: wide_len + 1, @allocator: c.allocator}
		DragQueryFileW(drop, u32(i), &u16(wide_path.data), u32(wide_len + 1))
		paths << string_from_wide2(&u16(wide_path.data), wide_len, c.allocator)
		wide_path.free()
	}
	point := POINT{}
	DragQueryPoint(drop, &point)
	DragFinish(drop)
	c.queue_drop(win.events, win_window_handle(win, slot_index).id, f32(point.x), f32(point.y), paths)
	paths.free()
}

// win_mouse_button returns the button of mouse button message `message`.
fn win_mouse_button(message u32, w_param u64) input.MouseButton {
	if message == c_win_wm_lbuttondown || message == c_win_wm_lbuttonup {
		return .mouse_left
	}
	if message == c_win_wm_rbuttondown || message == c_win_wm_rbuttonup {
		return .mouse_right
	}
	if message == c_win_wm_mbuttondown || message == c_win_wm_mbuttonup {
		return .mouse_middle
	}
	// the high word of wParam is `XBUTTON1` or `XBUTTON2`
	return if ((w_param >> 16) & 0xffff) == u64(2) { .mouse_x2 } else { .mouse_x1 }
}

// win_resize_window resizes the render target of window `slot_index` in place and queues a `resize` event.
fn (c &Context) win_resize_window(win &WinState, slot_index int, width int, height int) {
	image_slot := c.image_slot(win.windows[slot_index].image) or { return }
	c.backend_discard_image(image_slot)
	image_slot.desc.width = width
	image_slot.desc.height = height
	c.backend_make_image(image_slot) or { return }
	win.windows[slot_index].width = width
	win.windows[slot_index].height = height
	win.queue_event(slot_index, .resize, f32(width), f32(height), .mouse_none, .key_none, 0)
}

// hwnd_slot_index returns the window slot index owning `hwnd`, or `-1`.
fn (win &WinState) hwnd_slot_index(hwnd &void) int {
	for i := 0; i < win.windows.len; i++ {
		if win.windows[i].hwnd != nil && win.windows[i].hwnd == hwnd {
			return i
		}
	}
	return -1
}

fn (win &WinState) queue_event(slot_index int, event_type input.EventType, x f32, y f32, button input.MouseButton, key input.Key, num int) {
	win.events.push(input.Event{
		type:   event_type
		window: win_window_handle(win, slot_index).id
		x:      x
		y:      y
		button: button
		key:    key
		num:    num
	})
}

fn win_low_i16(value i64) int {
	low :: int(value & 0xffff)
	return if low >= 32768 { low - 65536 } else { low }
}

fn win_high_i16(value i64) int {
	return win_low_i16(value >> 16)
}
