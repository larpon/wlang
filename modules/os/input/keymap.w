// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// key_from_win_scancode returns the `Key` of a Windows PS/2 set-1 scancode (`WM_KEYDOWN` lParam bits 16-23, `extended` is the E0 flag in bit 24).
pub fn key_from_win_scancode(sc int, extended bool) Key {
	if !extended {
		if sc >= 1 && sc <= 0x58 {
			return key_from_code(sc)
		}
		return .key_none
	}
	if sc == 0x1c {
		return .key_kpenter
	}
	if sc == 0x1d {
		return .key_rightctrl
	}
	if sc == 0x35 {
		return .key_kpslash
	}
	if sc == 0x37 {
		return .key_sysrq // print screen
	}
	if sc == 0x38 {
		return .key_rightalt
	}
	if sc == 0x47 {
		return .key_home
	}
	if sc == 0x48 {
		return .key_up
	}
	if sc == 0x49 {
		return .key_pageup
	}
	if sc == 0x4b {
		return .key_left
	}
	if sc == 0x4d {
		return .key_right
	}
	if sc == 0x4f {
		return .key_end
	}
	if sc == 0x50 {
		return .key_down
	}
	if sc == 0x51 {
		return .key_pagedown
	}
	if sc == 0x52 {
		return .key_insert
	}
	if sc == 0x53 {
		return .key_delete
	}
	if sc == 0x5b {
		return .key_leftmeta
	}
	if sc == 0x5c {
		return .key_rightmeta
	}
	if sc == 0x5d {
		return .key_compose // menu key
	}
	return .key_none
}

// key_from_mac_keycode returns the `Key` of a macOS virtual keycode (Carbon `kVK_*`, the `keyCode` of Cocoa key events). ANSI layout positions.
pub fn key_from_mac_keycode(code int) Key {
	// the letter/digit block is unordered on macOS: one char per keycode
	// 0x00-0x2f, `_` marks the non-letter gaps the explicit checks handle
	letters :: 'asdfhgzxcv_bqweryt123465_97_80_ou_ip_lj_k____nm_'
	if code >= 0 && code < int(letters.len) {
		ch :: letters[code]
		if ch != `_` {
			return key_from_mac_char(int(ch))
		}
	}
	if code == 0x18 {
		return .key_equal
	}
	if code == 0x1b {
		return .key_minus
	}
	if code == 0x1e {
		return .key_rightbrace
	}
	if code == 0x21 {
		return .key_leftbrace
	}
	if code == 0x24 {
		return .key_enter
	}
	if code == 0x27 {
		return .key_apostrophe
	}
	if code == 0x29 {
		return .key_semicolon
	}
	if code == 0x2a {
		return .key_backslash
	}
	if code == 0x2b {
		return .key_comma
	}
	if code == 0x2c {
		return .key_slash
	}
	if code == 0x2f {
		return .key_dot
	}
	if code == 0x30 {
		return .key_tab
	}
	if code == 0x31 {
		return .key_space
	}
	if code == 0x32 {
		return .key_grave
	}
	if code == 0x33 {
		return .key_backspace
	}
	if code == 0x35 {
		return .key_esc
	}
	if code == 0x37 {
		return .key_leftmeta // command
	}
	if code == 0x38 {
		return .key_leftshift
	}
	if code == 0x39 {
		return .key_capslock
	}
	if code == 0x3a {
		return .key_leftalt // option
	}
	if code == 0x3b {
		return .key_leftctrl
	}
	if code == 0x3c {
		return .key_rightshift
	}
	if code == 0x3d {
		return .key_rightalt
	}
	if code == 0x3e {
		return .key_rightctrl
	}
	if code == 0x60 {
		return .key_f5
	}
	if code == 0x61 {
		return .key_f6
	}
	if code == 0x62 {
		return .key_f7
	}
	if code == 0x63 {
		return .key_f3
	}
	if code == 0x64 {
		return .key_f8
	}
	if code == 0x65 {
		return .key_f9
	}
	if code == 0x67 {
		return .key_f11
	}
	if code == 0x6d {
		return .key_f10
	}
	if code == 0x6f {
		return .key_f12
	}
	if code == 0x72 {
		return .key_insert // help on old boards
	}
	if code == 0x73 {
		return .key_home
	}
	if code == 0x74 {
		return .key_pageup
	}
	if code == 0x75 {
		return .key_delete // forward delete
	}
	if code == 0x76 {
		return .key_f4
	}
	if code == 0x77 {
		return .key_end
	}
	if code == 0x78 {
		return .key_f2
	}
	if code == 0x79 {
		return .key_pagedown
	}
	if code == 0x7a {
		return .key_f1
	}
	if code == 0x7b {
		return .key_left
	}
	if code == 0x7c {
		return .key_right
	}
	if code == 0x7d {
		return .key_down
	}
	if code == 0x7e {
		return .key_up
	}
	return .key_none
}

// key_from_mac_char returns the `Key` of ASCII letter/digit `ch`.
fn key_from_mac_char(ch int) Key {
	if ch >= int(`a`) && ch <= int(`z`) {
		row_q :: 'qwertyuiop'
		row_a :: 'asdfghjkl'
		row_z :: 'zxcvbnm'
		for i := 0; i < int(row_q.len); i++ {
			if int(row_q[i]) == ch {
				return key_from_code(16 + i)
			}
		}
		for i := 0; i < int(row_a.len); i++ {
			if int(row_a[i]) == ch {
				return key_from_code(30 + i)
			}
		}
		for i := 0; i < int(row_z.len); i++ {
			if int(row_z[i]) == ch {
				return key_from_code(44 + i)
			}
		}
	}
	if ch >= int(`1`) && ch <= int(`9`) {
		return key_from_code(2 + (ch - int(`1`)))
	}
	if ch == int(`0`) {
		return .key_0
	}
	return .key_none
}

// key_from_android_keycode returns the `Key` of an Android `AKEYCODE_*` value.
// NOTE: these is NOT for handling soft input / onscreen keyboards etc.
// Usually you will only ever need these if handling USB keyboards or similar on Android...
pub fn key_from_android_keycode(code int) Key {
	if code >= 7 && code <= 16 {
		// AKEYCODE_0..AKEYCODE_9
		if code == 7 {
			return .key_0
		}
		return key_from_code(2 + (code - 8))
	}
	if code >= 29 && code <= 54 {
		// AKEYCODE_A..AKEYCODE_Z: through the ASCII letter helper
		return key_from_mac_char(int(`a`) + (code - 29))
	}
	if code >= 131 && code <= 140 {
		// AKEYCODE_F1..AKEYCODE_F10
		return key_from_code(59 + (code - 131))
	}
	if code == 141 {
		return .key_f11
	}
	if code == 142 {
		return .key_f12
	}
	if code == 19 {
		return .key_up
	}
	if code == 20 {
		return .key_down
	}
	if code == 21 {
		return .key_left
	}
	if code == 22 {
		return .key_right
	}
	if code == 55 {
		return .key_comma
	}
	if code == 56 {
		return .key_dot
	}
	if code == 57 {
		return .key_leftalt
	}
	if code == 58 {
		return .key_rightalt
	}
	if code == 59 {
		return .key_leftshift
	}
	if code == 60 {
		return .key_rightshift
	}
	if code == 61 {
		return .key_tab
	}
	if code == 62 {
		return .key_space
	}
	if code == 66 {
		return .key_enter
	}
	if code == 67 {
		return .key_backspace
	}
	if code == 68 {
		return .key_grave
	}
	if code == 69 {
		return .key_minus
	}
	if code == 70 {
		return .key_equal
	}
	if code == 71 {
		return .key_leftbrace
	}
	if code == 72 {
		return .key_rightbrace
	}
	if code == 73 {
		return .key_backslash
	}
	if code == 74 {
		return .key_semicolon
	}
	if code == 75 {
		return .key_apostrophe
	}
	if code == 76 {
		return .key_slash
	}
	if code == 92 {
		return .key_pageup
	}
	if code == 93 {
		return .key_pagedown
	}
	if code == 4 {
		// AKEYCODE_BACK
		return .key_back
	}
	if code == 111 {
		return .key_esc
	}
	if code == 112 {
		return .key_delete
	}
	if code == 113 {
		return .key_leftctrl
	}
	if code == 114 {
		return .key_rightctrl
	}
	if code == 115 {
		return .key_capslock
	}
	if code == 116 {
		return .key_scrolllock
	}
	if code == 117 {
		return .key_leftmeta
	}
	if code == 118 {
		return .key_rightmeta
	}
	if code == 120 {
		return .key_sysrq
	}
	if code == 122 {
		return .key_home
	}
	if code == 123 {
		return .key_end
	}
	if code == 124 {
		return .key_insert
	}
	return .key_none
}

// c_hid_to_evdev maps a USB HID keyboard usage id (`0x00` to `0x67`) to equivalent evdev keycode, `0` if none.
c_hid_to_evdev :: [104]u8{
	0, 0, 0, 0, 30, 48, 46, 32, 18, 33, 34, 35, 23,
	36, 37, 38, 50, 49, 24, 25, 16, 19, 31, 20, 22, 47,
	17, 45, 21, 44, 2, 3, 4, 5, 6, 7, 8, 9, 10,
	11, 28, 1, 14, 15, 57, 12, 13, 26, 27, 43, 43, 39,
	40, 41, 51, 52, 53, 58, 59, 60, 61, 62, 63, 64, 65,
	66, 67, 68, 87, 88, 99, 70, 119, 110, 102, 104, 111, 107,
	109, 106, 105, 108, 103, 69, 98, 55, 74, 78, 96, 79, 80,
	81, 75, 76, 77, 71, 72, 73, 82, 83, 86, 127, 116, 117,
}

// 0x00 reserved / error rollover codes
// 0x04 a b c d e f g h
// 0x0c i j k l m n o p
// 0x14 q r s t u v w x
// 0x1c y z
// 0x1e 1 to 9 and 0
// 0x28 enter esc backspace tab space
// 0x2d - = [ ] \ non-US# ; ' ` , . /
// 0x39 capslock
// 0x3a f1 to f12
// 0x46 printscreen scrolllock pause
// 0x49 insert home pageup delete end pagedown
// 0x4f right left down up
// 0x53 numlock kp/ kp* kp- kp+ kpenter
// 0x59 kp1 to kp9, kp0, kp.
// 0x64 102nd compose power kp=

// key_from_usb_hid returns the `Key` of USB HID keyboard usage id `code`.
// NOTE: some libraries, like SDL, call this a scancode
pub fn key_from_usb_hid(code int) Key {
	if code >= 0 && code < c_hid_to_evdev.len {
		return key_from_code(int(c_hid_to_evdev[code]))
	}
	// 0x68 to 0x73, F13 to F24, run in order
	if code >= 0x68 && code <= 0x73 {
		return key_from_code(183 + code - 0x68)
	}
	// 0xe0 to 0xe7, eight modifiers
	if code >= 0xe0 && code <= 0xe7 {
		return key_from_code(int(c_hid_modifier_to_evdev[code - 0xe0]))
	}
	return key_from_hid_tail(code)
}

// c_hid_modifier_to_evdev maps a USB HID modifier usage id (`0xe0` to `0xe7`) to equivalent evdev keycode.
c_hid_modifier_to_evdev :: [8]u8{29, 42, 56, 125, 97, 54, 100, 126}

// key_from_hid_tail returns the `Key` of the editing, media and international usage ids above `0x73`.
fn key_from_hid_tail(code int) Key {
	if code == 0x74 {
		return key_from_code(134) // open
	}
	if code == 0x75 {
		return key_from_code(138) // help
	}
	if code == 0x76 {
		return key_from_code(130) // menu
	}
	if code == 0x77 {
		return .key_front
	}
	if code == 0x78 {
		return key_from_code(128) // stop
	}
	if code == 0x79 {
		return .key_again
	}
	if code == 0x7a {
		return key_from_code(131) // undo
	}
	if code == 0x7b {
		return key_from_code(137) // cut
	}
	if code == 0x7c {
		return key_from_code(133) // copy
	}
	if code == 0x7d {
		return key_from_code(135) // paste
	}
	if code == 0x7e {
		return key_from_code(136) // find
	}
	if code == 0x7f {
		return .key_mute
	}
	if code == 0x80 {
		return .key_volumeup
	}
	if code == 0x81 {
		return .key_volumedown
	}
	if code == 0x85 {
		return .key_kpcomma
	}
	if code == 0x87 {
		return .key_ro
	}
	if code == 0x88 {
		return .key_katakanahiragana
	}
	if code == 0x89 {
		return .key_yen
	}
	if code == 0x8a {
		return .key_henkan
	}
	if code == 0x8b {
		return .key_muhenkan
	}
	if code == 0x8c {
		return .key_kpjpcomma
	}
	if code == 0x90 {
		return .key_hangeul
	}
	if code == 0x91 {
		return .key_hanja
	}
	if code == 0x92 {
		return .key_katakana
	}
	if code == 0x93 {
		return .key_hiragana
	}
	if code == 0x94 {
		return .key_zenkakuhankaku
	}
	return .key_none
}

// DOMCode is a `KeyboardEvent.code` value of the W3C UI Events spec and its USB HID usage id.
struct DOMCode {
	name string
	hid  u8
}

c_dom_codes :: [132]DOMCode{
	DOMCode{name: 'KeyA', hid: 0x04},
	DOMCode{name: 'KeyB', hid: 0x05},
	DOMCode{name: 'KeyC', hid: 0x06},
	DOMCode{name: 'KeyD', hid: 0x07},
	DOMCode{name: 'KeyE', hid: 0x08},
	DOMCode{name: 'KeyF', hid: 0x09},
	DOMCode{name: 'KeyG', hid: 0x0a},
	DOMCode{name: 'KeyH', hid: 0x0b},
	DOMCode{name: 'KeyI', hid: 0x0c},
	DOMCode{name: 'KeyJ', hid: 0x0d},
	DOMCode{name: 'KeyK', hid: 0x0e},
	DOMCode{name: 'KeyL', hid: 0x0f},
	DOMCode{name: 'KeyM', hid: 0x10},
	DOMCode{name: 'KeyN', hid: 0x11},
	DOMCode{name: 'KeyO', hid: 0x12},
	DOMCode{name: 'KeyP', hid: 0x13},
	DOMCode{name: 'KeyQ', hid: 0x14},
	DOMCode{name: 'KeyR', hid: 0x15},
	DOMCode{name: 'KeyS', hid: 0x16},
	DOMCode{name: 'KeyT', hid: 0x17},
	DOMCode{name: 'KeyU', hid: 0x18},
	DOMCode{name: 'KeyV', hid: 0x19},
	DOMCode{name: 'KeyW', hid: 0x1a},
	DOMCode{name: 'KeyX', hid: 0x1b},
	DOMCode{name: 'KeyY', hid: 0x1c},
	DOMCode{name: 'KeyZ', hid: 0x1d},
	DOMCode{name: 'Digit1', hid: 0x1e},
	DOMCode{name: 'Digit2', hid: 0x1f},
	DOMCode{name: 'Digit3', hid: 0x20},
	DOMCode{name: 'Digit4', hid: 0x21},
	DOMCode{name: 'Digit5', hid: 0x22},
	DOMCode{name: 'Digit6', hid: 0x23},
	DOMCode{name: 'Digit7', hid: 0x24},
	DOMCode{name: 'Digit8', hid: 0x25},
	DOMCode{name: 'Digit9', hid: 0x26},
	DOMCode{name: 'Digit0', hid: 0x27},
	DOMCode{name: 'Enter', hid: 0x28},
	DOMCode{name: 'Escape', hid: 0x29},
	DOMCode{name: 'Backspace', hid: 0x2a},
	DOMCode{name: 'Tab', hid: 0x2b},
	DOMCode{name: 'Space', hid: 0x2c},
	DOMCode{name: 'Minus', hid: 0x2d},
	DOMCode{name: 'Equal', hid: 0x2e},
	DOMCode{name: 'BracketLeft', hid: 0x2f},
	DOMCode{name: 'BracketRight', hid: 0x30},
	DOMCode{name: 'Backslash', hid: 0x31},
	DOMCode{name: 'IntlHash', hid: 0x32},
	DOMCode{name: 'Semicolon', hid: 0x33},
	DOMCode{name: 'Quote', hid: 0x34},
	DOMCode{name: 'Backquote', hid: 0x35},
	DOMCode{name: 'Comma', hid: 0x36},
	DOMCode{name: 'Period', hid: 0x37},
	DOMCode{name: 'Slash', hid: 0x38},
	DOMCode{name: 'CapsLock', hid: 0x39},
	DOMCode{name: 'F1', hid: 0x3a},
	DOMCode{name: 'F2', hid: 0x3b},
	DOMCode{name: 'F3', hid: 0x3c},
	DOMCode{name: 'F4', hid: 0x3d},
	DOMCode{name: 'F5', hid: 0x3e},
	DOMCode{name: 'F6', hid: 0x3f},
	DOMCode{name: 'F7', hid: 0x40},
	DOMCode{name: 'F8', hid: 0x41},
	DOMCode{name: 'F9', hid: 0x42},
	DOMCode{name: 'F10', hid: 0x43},
	DOMCode{name: 'F11', hid: 0x44},
	DOMCode{name: 'F12', hid: 0x45},
	DOMCode{name: 'PrintScreen', hid: 0x46},
	DOMCode{name: 'ScrollLock', hid: 0x47},
	DOMCode{name: 'Pause', hid: 0x48},
	DOMCode{name: 'Insert', hid: 0x49},
	DOMCode{name: 'Home', hid: 0x4a},
	DOMCode{name: 'PageUp', hid: 0x4b},
	DOMCode{name: 'Delete', hid: 0x4c},
	DOMCode{name: 'End', hid: 0x4d},
	DOMCode{name: 'PageDown', hid: 0x4e},
	DOMCode{name: 'ArrowRight', hid: 0x4f},
	DOMCode{name: 'ArrowLeft', hid: 0x50},
	DOMCode{name: 'ArrowDown', hid: 0x51},
	DOMCode{name: 'ArrowUp', hid: 0x52},
	DOMCode{name: 'NumLock', hid: 0x53},
	DOMCode{name: 'NumpadDivide', hid: 0x54},
	DOMCode{name: 'NumpadMultiply', hid: 0x55},
	DOMCode{name: 'NumpadSubtract', hid: 0x56},
	DOMCode{name: 'NumpadAdd', hid: 0x57},
	DOMCode{name: 'NumpadEnter', hid: 0x58},
	DOMCode{name: 'Numpad1', hid: 0x59},
	DOMCode{name: 'Numpad2', hid: 0x5a},
	DOMCode{name: 'Numpad3', hid: 0x5b},
	DOMCode{name: 'Numpad4', hid: 0x5c},
	DOMCode{name: 'Numpad5', hid: 0x5d},
	DOMCode{name: 'Numpad6', hid: 0x5e},
	DOMCode{name: 'Numpad7', hid: 0x5f},
	DOMCode{name: 'Numpad8', hid: 0x60},
	DOMCode{name: 'Numpad9', hid: 0x61},
	DOMCode{name: 'Numpad0', hid: 0x62},
	DOMCode{name: 'NumpadDecimal', hid: 0x63},
	DOMCode{name: 'IntlBackslash', hid: 0x64},
	DOMCode{name: 'ContextMenu', hid: 0x65},
	DOMCode{name: 'Power', hid: 0x66},
	DOMCode{name: 'NumpadEqual', hid: 0x67},
	DOMCode{name: 'F13', hid: 0x68},
	DOMCode{name: 'F14', hid: 0x69},
	DOMCode{name: 'F15', hid: 0x6a},
	DOMCode{name: 'F16', hid: 0x6b},
	DOMCode{name: 'F17', hid: 0x6c},
	DOMCode{name: 'F18', hid: 0x6d},
	DOMCode{name: 'F19', hid: 0x6e},
	DOMCode{name: 'F20', hid: 0x6f},
	DOMCode{name: 'F21', hid: 0x70},
	DOMCode{name: 'F22', hid: 0x71},
	DOMCode{name: 'F23', hid: 0x72},
	DOMCode{name: 'F24', hid: 0x73},
	DOMCode{name: 'Help', hid: 0x75},
	DOMCode{name: 'AudioVolumeMute', hid: 0x7f},
	DOMCode{name: 'AudioVolumeUp', hid: 0x80},
	DOMCode{name: 'AudioVolumeDown', hid: 0x81},
	DOMCode{name: 'NumpadComma', hid: 0x85},
	DOMCode{name: 'IntlRo', hid: 0x87},
	DOMCode{name: 'KanaMode', hid: 0x88},
	DOMCode{name: 'IntlYen', hid: 0x89},
	DOMCode{name: 'Convert', hid: 0x8a},
	DOMCode{name: 'NonConvert', hid: 0x8b},
	DOMCode{name: 'Lang1', hid: 0x90},
	DOMCode{name: 'Lang2', hid: 0x91},
	DOMCode{name: 'ControlLeft', hid: 0xe0},
	DOMCode{name: 'ShiftLeft', hid: 0xe1},
	DOMCode{name: 'AltLeft', hid: 0xe2},
	DOMCode{name: 'MetaLeft', hid: 0xe3},
	DOMCode{name: 'ControlRight', hid: 0xe4},
	DOMCode{name: 'ShiftRight', hid: 0xe5},
	DOMCode{name: 'AltRight', hid: 0xe6},
	DOMCode{name: 'MetaRight', hid: 0xe7},
}

// key_from_dom_code returns the `Key` of browser `KeyboardEvent.code` value `code`, or `.key_none` if unknown.
pub fn key_from_dom_code(code string) Key {
	for dom_code in c_dom_codes {
		if dom_code.name == code {
			return key_from_usb_hid(int(dom_code.hid))
		}
	}
	return .key_none
}
