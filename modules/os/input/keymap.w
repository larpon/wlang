// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// key_from_win_scancode returns the `Key` of a Windows PS/2 set-1 scancode (`WM_KEYDOWN` lParam bits 16-23, `extended` is the E0 flag in bit 24).
pub fn key_from_win_scancode(sc int, extended bool) Key {
	if !extended {
		if sc >= 1 && sc <= 0x58 {
			return key_from_code(sc)
		}
		return Key.key_none
	}
	if sc == 0x1c {
		return Key.key_kpenter
	}
	if sc == 0x1d {
		return Key.key_rightctrl
	}
	if sc == 0x35 {
		return Key.key_kpslash
	}
	if sc == 0x37 {
		return Key.key_sysrq // print screen
	}
	if sc == 0x38 {
		return Key.key_rightalt
	}
	if sc == 0x47 {
		return Key.key_home
	}
	if sc == 0x48 {
		return Key.key_up
	}
	if sc == 0x49 {
		return Key.key_pageup
	}
	if sc == 0x4b {
		return Key.key_left
	}
	if sc == 0x4d {
		return Key.key_right
	}
	if sc == 0x4f {
		return Key.key_end
	}
	if sc == 0x50 {
		return Key.key_down
	}
	if sc == 0x51 {
		return Key.key_pagedown
	}
	if sc == 0x52 {
		return Key.key_insert
	}
	if sc == 0x53 {
		return Key.key_delete
	}
	if sc == 0x5b {
		return Key.key_leftmeta
	}
	if sc == 0x5c {
		return Key.key_rightmeta
	}
	if sc == 0x5d {
		return Key.key_compose // menu key
	}
	return Key.key_none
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
		return Key.key_equal
	}
	if code == 0x1b {
		return Key.key_minus
	}
	if code == 0x1e {
		return Key.key_rightbrace
	}
	if code == 0x21 {
		return Key.key_leftbrace
	}
	if code == 0x24 {
		return Key.key_enter
	}
	if code == 0x27 {
		return Key.key_apostrophe
	}
	if code == 0x29 {
		return Key.key_semicolon
	}
	if code == 0x2a {
		return Key.key_backslash
	}
	if code == 0x2b {
		return Key.key_comma
	}
	if code == 0x2c {
		return Key.key_slash
	}
	if code == 0x2f {
		return Key.key_dot
	}
	if code == 0x30 {
		return Key.key_tab
	}
	if code == 0x31 {
		return Key.key_space
	}
	if code == 0x32 {
		return Key.key_grave
	}
	if code == 0x33 {
		return Key.key_backspace
	}
	if code == 0x35 {
		return Key.key_esc
	}
	if code == 0x37 {
		return Key.key_leftmeta // command
	}
	if code == 0x38 {
		return Key.key_leftshift
	}
	if code == 0x39 {
		return Key.key_capslock
	}
	if code == 0x3a {
		return Key.key_leftalt // option
	}
	if code == 0x3b {
		return Key.key_leftctrl
	}
	if code == 0x3c {
		return Key.key_rightshift
	}
	if code == 0x3d {
		return Key.key_rightalt
	}
	if code == 0x3e {
		return Key.key_rightctrl
	}
	if code == 0x60 {
		return Key.key_f5
	}
	if code == 0x61 {
		return Key.key_f6
	}
	if code == 0x62 {
		return Key.key_f7
	}
	if code == 0x63 {
		return Key.key_f3
	}
	if code == 0x64 {
		return Key.key_f8
	}
	if code == 0x65 {
		return Key.key_f9
	}
	if code == 0x67 {
		return Key.key_f11
	}
	if code == 0x6d {
		return Key.key_f10
	}
	if code == 0x6f {
		return Key.key_f12
	}
	if code == 0x72 {
		return Key.key_insert // help on old boards
	}
	if code == 0x73 {
		return Key.key_home
	}
	if code == 0x74 {
		return Key.key_pageup
	}
	if code == 0x75 {
		return Key.key_delete // forward delete
	}
	if code == 0x76 {
		return Key.key_f4
	}
	if code == 0x77 {
		return Key.key_end
	}
	if code == 0x78 {
		return Key.key_f2
	}
	if code == 0x79 {
		return Key.key_pagedown
	}
	if code == 0x7a {
		return Key.key_f1
	}
	if code == 0x7b {
		return Key.key_left
	}
	if code == 0x7c {
		return Key.key_right
	}
	if code == 0x7d {
		return Key.key_down
	}
	if code == 0x7e {
		return Key.key_up
	}
	return Key.key_none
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
		return Key.key_0
	}
	return Key.key_none
}

// key_from_android_keycode returns the `Key` of an Android `AKEYCODE_*` value.
// NOTE: these is NOT for handling soft input / onscreen keyboards etc.
// Usually you will only ever need these if handling USB keyboards or similar on Android...
pub fn key_from_android_keycode(code int) Key {
	if code >= 7 && code <= 16 {
		// AKEYCODE_0..AKEYCODE_9
		if code == 7 {
			return Key.key_0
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
		return Key.key_f11
	}
	if code == 142 {
		return Key.key_f12
	}
	if code == 19 {
		return Key.key_up
	}
	if code == 20 {
		return Key.key_down
	}
	if code == 21 {
		return Key.key_left
	}
	if code == 22 {
		return Key.key_right
	}
	if code == 55 {
		return Key.key_comma
	}
	if code == 56 {
		return Key.key_dot
	}
	if code == 57 {
		return Key.key_leftalt
	}
	if code == 58 {
		return Key.key_rightalt
	}
	if code == 59 {
		return Key.key_leftshift
	}
	if code == 60 {
		return Key.key_rightshift
	}
	if code == 61 {
		return Key.key_tab
	}
	if code == 62 {
		return Key.key_space
	}
	if code == 66 {
		return Key.key_enter
	}
	if code == 67 {
		return Key.key_backspace
	}
	if code == 68 {
		return Key.key_grave
	}
	if code == 69 {
		return Key.key_minus
	}
	if code == 70 {
		return Key.key_equal
	}
	if code == 71 {
		return Key.key_leftbrace
	}
	if code == 72 {
		return Key.key_rightbrace
	}
	if code == 73 {
		return Key.key_backslash
	}
	if code == 74 {
		return Key.key_semicolon
	}
	if code == 75 {
		return Key.key_apostrophe
	}
	if code == 76 {
		return Key.key_slash
	}
	if code == 92 {
		return Key.key_pageup
	}
	if code == 93 {
		return Key.key_pagedown
	}
	if code == 111 {
		return Key.key_esc
	}
	if code == 112 {
		return Key.key_delete
	}
	if code == 113 {
		return Key.key_leftctrl
	}
	if code == 114 {
		return Key.key_rightctrl
	}
	if code == 115 {
		return Key.key_capslock
	}
	if code == 116 {
		return Key.key_scrolllock
	}
	if code == 117 {
		return Key.key_leftmeta
	}
	if code == 118 {
		return Key.key_rightmeta
	}
	if code == 120 {
		return Key.key_sysrq
	}
	if code == 122 {
		return Key.key_home
	}
	if code == 123 {
		return Key.key_end
	}
	if code == 124 {
		return Key.key_insert
	}
	return Key.key_none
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
		return Key.key_front
	}
	if code == 0x78 {
		return key_from_code(128) // stop
	}
	if code == 0x79 {
		return Key.key_again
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
		return Key.key_mute
	}
	if code == 0x80 {
		return Key.key_volumeup
	}
	if code == 0x81 {
		return Key.key_volumedown
	}
	if code == 0x85 {
		return Key.key_kpcomma
	}
	if code == 0x87 {
		return Key.key_ro
	}
	if code == 0x88 {
		return Key.key_katakanahiragana
	}
	if code == 0x89 {
		return Key.key_yen
	}
	if code == 0x8a {
		return Key.key_henkan
	}
	if code == 0x8b {
		return Key.key_muhenkan
	}
	if code == 0x8c {
		return Key.key_kpjpcomma
	}
	if code == 0x90 {
		return Key.key_hangeul
	}
	if code == 0x91 {
		return Key.key_hanja
	}
	if code == 0x92 {
		return Key.key_katakana
	}
	if code == 0x93 {
		return Key.key_hiragana
	}
	if code == 0x94 {
		return Key.key_zenkakuhankaku
	}
	return Key.key_none
}
