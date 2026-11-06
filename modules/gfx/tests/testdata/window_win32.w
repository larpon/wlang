$import gfx
$import os.input
$import time

user32 :: $system_library 'user32'

$c user32 {
	#include <windows.h>
	$flag .ld -luser32
}

// INPUT of a keyboard or mouse event, `KEYBDINPUT` and `MOUSEINPUT` share the union at offset 8
@[foreign: user32; typedef; size: 40]
struct INPUT {
	type u32
}

fn FindWindowW(class_name &u16, title &u16) &void $foreign user32
fn SetWindowPos(hwnd &void, insert_after &void, x i32, y i32, width i32, height i32, flags u32) int $foreign user32
fn PostMessageW(hwnd &void, message u32, w_param u64, l_param i64) int $foreign user32
fn SendInput(count u32, inputs &INPUT, size i32) u32 $foreign user32
fn SetForegroundWindow(hwnd &void) int $foreign user32
fn SetCursorPos(x i32, y i32) int $foreign user32

c_wm_close :: u32(0x0010)
c_wm_settingchange :: u32(0x001A)
c_wm_displaychange :: u32(0x007E)
c_spi_setworkarea :: u32(0x002F)
c_swp_nomove_nozorder :: u32(0x0002 | 0x0004)
c_input_keyboard :: u32(1)
c_keyeventf_scancode :: u32(0x0008)
c_keyeventf_keyup :: u32(0x0002)

fn pump(gfx_context &gfx.Context, ms int, events []input.Event) {
	ev := input.Event{}
	for i := 0; i < ms / 10; i++ {
		for gfx_context.poll_event(&ev) {
			events << ev
		}
		time.sleep(10 * time.millisecond)
	}
}

fn has_event(events []input.Event, event_type input.EventType) bool {
	for _, ev in events {
		if ev.type == event_type {
			return true
		}
	}
	return false
}

fn send_key(scan_code u16, is_release bool) {
	key_input := [40]u8{}
	// KEYBDINPUT is wVk u16, wScan u16, dwFlags u32, time u32 and dwExtraInfo
	key_input[0] = u8(c_input_keyboard)
	key_input[10] = u8(scan_code & 0xff)
	key_input[11] = u8(scan_code >> 8)
	flags :: if is_release { c_keyeventf_scancode | c_keyeventf_keyup } else { c_keyeventf_scancode }
	key_input[12] = u8(flags)
	assert SendInput(1, &INPUT(&void(&key_input[0])), 40) == u32(1)
}

fn check_displays(gfx_context &gfx.Context) gfx.DisplayInfo {
	displays :: gfx_context.displays(context.temp_allocator)
	assert displays.len > 0
	primary :: gfx_context.primary_display()
	assert displays[0].id == primary.id
	info :: gfx_context.display_info(primary) or { panic(err.msg()) }
	assert info.is_primary
	assert info.bounds.w > 0 && info.bounds.h > 0
	assert info.usable_bounds.w > 0 && info.usable_bounds.w <= info.bounds.w
	assert info.scale > 0.0
	assert info.name().starts_with('DISPLAY'), info.name()
	assert gfx_context.display_at(info.bounds.x, info.bounds.y).id == primary.id
	assert gfx_context.pointer_display().id == primary.id
	return info
}

fn win32_window() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	info := check_displays(gfx_context)
	events := []input.Event{@allocator: context.temp_allocator}
	window := gfx_context.make_window(
		width:   200
		height:  120
		x:       gfx.c_window_pos_centered
		y:       gfx.c_window_pos_centered
		display: info.display
		title:   'W win32 test'
	) or { panic(err.msg()) }
	usable :: info.usable_bounds
	assert gfx_context.window_x(window) == usable.x + ((usable.w - 200) / 2)
	assert gfx_context.window_y(window) == usable.y + ((usable.h - 120) / 2)
	assert gfx_context.window_display(window).id == info.display.id
	for _ in 0..5 {
		gfx_context.begin_pass(target: gfx_context.window_image(window) or { panic(err.msg()) }, clear_color: gfx.rgb(200, 30, 40)) or {
			panic(err.msg())
		}
		gfx_context.end_pass()
		gfx_context.present(window) or { panic(err.msg()) }
	}
	gfx_context.set_window_pos(window, 50, 60) or { panic(err.msg()) }
	pump(gfx_context, 100, events)
	assert gfx_context.window_x(window) == 50
	assert gfx_context.window_y(window) == 60
	// the client area stays in place without a frame
	gfx_context.set_window_decorated(window, false) or { panic(err.msg()) }
	assert !gfx_context.is_window_decorated(window)
	assert gfx_context.window_x(window) == 50 && gfx_context.window_width(window) == 200
	gfx_context.set_window_decorated(window, true) or { panic(err.msg()) }
	assert gfx_context.window_x(window) == 50 && gfx_context.window_height(window) == 120
	hwnd :: FindWindowW('W gfx'.to_wide(allocator: context.temp_allocator), 'W win32 test'.to_wide(allocator: context.temp_allocator))
	assert hwnd != nil
	// keyboard
	SetForegroundWindow(hwnd)
	pump(gfx_context, 100, events)
	send_key(0x1E, false)
	send_key(0x1E, true)
	pump(gfx_context, 200, events)
	is_key_a_down := false
	for _, ev in events {
		if ev.type == .key_down && ev.key == .key_a {
			is_key_a_down = true
		}
	}
	assert is_key_a_down
	// mouse
	SetCursorPos(i32(gfx_context.window_x(window) + 20), i32(gfx_context.window_y(window) + 30))
	pump(gfx_context, 200, events)
	assert has_event(events, .mouse_move)
	// resize by another program
	SetWindowPos(hwnd, nil, 0, 0, 400, 300, c_swp_nomove_nozorder)
	pump(gfx_context, 100, events)
	assert has_event(events, .resize)
	assert gfx_context.window_width(window) < 400 && gfx_context.window_width(window) > 200
	image :: gfx_context.window_image(window) or { panic(err.msg()) }
	assert gfx_context.image_width(image) == gfx_context.window_width(window)
	gfx_context.present(window) or { panic(err.msg()) }
	// display change notices read the displays again, wine keeps the work area of `SPI_SETWORKAREA` out of
	// `GetMonitorInfoW`, so nothing changes and no display events arrive
	PostMessageW(hwnd, c_wm_displaychange, 32, 0)
	PostMessageW(hwnd, c_wm_settingchange, u64(c_spi_setworkarea), 0)
	pump(gfx_context, 100, events)
	assert !has_event(events, .display_changed) && !has_event(events, .display_added)
	assert !has_event(events, .display_removed)
	reread :: gfx_context.display_info(info.display) or { panic(err.msg()) }
	assert reread.eq(&info)
	// close button
	PostMessageW(hwnd, c_wm_close, 0, 0)
	pump(gfx_context, 100, events)
	assert has_event(events, .window_close)
	assert gfx_context.window_should_close(window)
	gfx_context.close_window(window)
	assert gfx_context.window_width(window) == 0
	assert gfx_context.open_gamepads() == 0
	gfx_context.close_gamepads()
	gfx_context.free()
	println('win32 window ok')
}

$if !@os.windows {
	$error('window_win32.w is a Windows program, build it with `-os windows`')
}

fn main() {
	win32_window()
}
