// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `os.input` handles OS event inputs for keyboards, mouse, scroll, window, touch, gamepad etc.
// `os.input` can also be used to programmatically send events (sending to the OS is WIP)
//
// ```w
// $import os.input
//
// inp := input.new() or { panic(err.msg()) }
// inp.send_mouse_move(10.0, 20.0)
// inp.send_key(.key_a, true)
// if inp.key_pressed(.key_esc) {
// 	// ...
// }
// inp.free()
// ```
$import mem

$load './keymap.w'

pub enum EventType {
	none
	window_close
	resize
	mouse_move
	mouse_down
	mouse_up
	scroll // scrolled `x` and `y` steps (wheel notches - up/right is positive)
	key_down
	key_up
	focus_in // the window gained keyboard focus
	focus_out // the window lost keyboard focus
	pad_button_down // gamepad `pad` button `num` pressed
	pad_button_up // gamepad `pad` button `num` released
	pad_axis // gamepad `pad` axis `num` moved to `x` (-1.0 to 1.0)
	pad_connect // gamepad `pad` connected
	pad_disconnect // gamepad `pad` disconnected
	touch_down // touch point `num` (id) began at (`x`, `y`) window pixels
	touch_up // touch point `num` ended
	touch_move // touch point `num` moved to (`x`, `y`)
	display_added // display of id `num` connected
	display_removed // display of id `num` disconnected
	display_changed // bounds, usable bounds, mode, scale, primary flag or name of display of id `num` changed
	drag_enter // drag entered the window at (`x`, `y`)
	drag_move // drag moved to (`x`, `y`)
	drag_leave // drag files left the window without a drop
	drop_file // file of path id `num` was dropped at (`x`, `y`) NOTE: `gfx` returns path from `dropped_path(num)`
	drop_complete // drop of `num` at (`x`, `y`) ended after all `drop_file` events
}

// Key represents a *physical* keyboard key
pub enum Key {
	key_none             = 0
	key_esc              = 1
	key_1                = 2
	key_2                = 3
	key_3                = 4
	key_4                = 5
	key_5                = 6
	key_6                = 7
	key_7                = 8
	key_8                = 9
	key_9                = 10
	key_0                = 11
	key_minus            = 12
	key_equal            = 13
	key_backspace        = 14
	key_tab              = 15
	key_q                = 16
	key_w                = 17
	key_e                = 18
	key_r                = 19
	key_t                = 20
	key_y                = 21
	key_u                = 22
	key_i                = 23
	key_o                = 24
	key_p                = 25
	key_leftbrace        = 26
	key_rightbrace       = 27
	key_enter            = 28
	key_leftctrl         = 29
	key_a                = 30
	key_s                = 31
	key_d                = 32
	key_f                = 33
	key_g                = 34
	key_h                = 35
	key_j                = 36
	key_k                = 37
	key_l                = 38
	key_semicolon        = 39
	key_apostrophe       = 40
	key_grave            = 41
	key_leftshift        = 42
	key_backslash        = 43
	key_z                = 44
	key_x                = 45
	key_c                = 46
	key_v                = 47
	key_b                = 48
	key_n                = 49
	key_m                = 50
	key_comma            = 51
	key_dot              = 52
	key_slash            = 53
	key_rightshift       = 54
	key_kpasterisk       = 55
	key_leftalt          = 56
	key_space            = 57
	key_capslock         = 58
	key_f1               = 59
	key_f2               = 60
	key_f3               = 61
	key_f4               = 62
	key_f5               = 63
	key_f6               = 64
	key_f7               = 65
	key_f8               = 66
	key_f9               = 67
	key_f10              = 68
	key_numlock          = 69
	key_scrolllock       = 70
	key_kp7              = 71
	key_kp8              = 72
	key_kp9              = 73
	key_kpminus          = 74
	key_kp4              = 75
	key_kp5              = 76
	key_kp6              = 77
	key_kpplus           = 78
	key_kp1              = 79
	key_kp2              = 80
	key_kp3              = 81
	key_kp0              = 82
	key_kpdot            = 83
	key_84               = 84
	key_zenkakuhankaku   = 85
	key_102nd            = 86
	key_f11              = 87
	key_f12              = 88
	key_ro               = 89
	key_katakana         = 90
	key_hiragana         = 91
	key_henkan           = 92
	key_katakanahiragana = 93
	key_muhenkan         = 94
	key_kpjpcomma        = 95
	key_kpenter          = 96
	key_rightctrl        = 97
	key_kpslash          = 98
	key_sysrq            = 99
	key_rightalt         = 100
	key_linefeed         = 101
	key_home             = 102
	key_up               = 103
	key_pageup           = 104
	key_left             = 105
	key_right            = 106
	key_end              = 107
	key_down             = 108
	key_pagedown         = 109
	key_insert           = 110
	key_delete           = 111
	key_macro            = 112
	key_mute             = 113
	key_volumedown       = 114
	key_volumeup         = 115
	key_116              = 116
	key_kpequal          = 117
	key_kpplusminus      = 118
	key_pause            = 119
	key_120              = 120
	key_kpcomma          = 121
	key_hangeul          = 122
	key_hanja            = 123
	key_yen              = 124
	key_leftmeta         = 125
	key_rightmeta        = 126
	key_compose          = 127
	key_128              = 128
	key_again            = 129
	key_130              = 130
	key_131              = 131
	key_front            = 132
	key_133              = 133
	key_134              = 134
	key_135              = 135
	key_136              = 136
	key_137              = 137
	key_138              = 138
	key_139              = 139
	key_140              = 140
	key_setup            = 141
	key_142              = 142
	key_143              = 143
	key_144              = 144
	key_sendfile         = 145
	key_deletefile       = 146
	key_xfer             = 147
	key_prog1            = 148
	key_prog2            = 149
	key_150              = 150
	key_msdos            = 151
	key_152              = 152
	key_153              = 153
	key_cyclewindows     = 154
	key_mail             = 155
	key_156              = 156
	key_computer         = 157
	key_back             = 158 // Back key on Android and some mice and keyboards
	key_159              = 159
	key_closecd          = 160
	key_ejectcd          = 161
	key_ejectclosecd     = 162
	key_nextsong         = 163
	key_playpause        = 164
	key_previoussong     = 165
	key_stopcd           = 166
	key_record           = 167
	key_rewind           = 168
	key_169              = 169
	key_iso              = 170
	key_171              = 171
	key_172              = 172
	key_173              = 173
	key_174              = 174
	key_move             = 175
	key_edit             = 176
	key_scrollup         = 177
	key_scrolldown       = 178
	key_kpleftparen      = 179
	key_kprightparen     = 180
	key_181              = 181
	key_182              = 182
	key_f13              = 183
	key_f14              = 184
	key_f15              = 185
	key_f16              = 186
	key_f17              = 187
	key_f18              = 188
	key_f19              = 189
	key_f20              = 190
	key_f21              = 191
	key_f22              = 192
	key_f23              = 193
	key_f24              = 194
	key_195              = 195
	key_196              = 196
	key_197              = 197
	key_198              = 198
	key_199              = 199
	key_playcd           = 200
	key_pausecd          = 201
	key_prog3            = 202
	key_prog4            = 203
	key_204              = 204
	key_suspend          = 205
	key_206              = 206
	key_play             = 207
	key_fastforward      = 208
	key_bassboost        = 209
	key_210              = 210
	key_hp               = 211
	key_camera           = 212
	key_sound            = 213
	key_question         = 214
	key_email            = 215
	key_chat             = 216
	key_search           = 217
	key_connect          = 218
	key_219              = 219
	key_sport            = 220
	key_shop             = 221
	key_alterase         = 222
	key_223              = 223
	key_brightnessdown   = 224
	key_brightnessup     = 225
	key_media            = 226
	key_227              = 227
	key_kbdillumtoggle   = 228
	key_kbdillumdown     = 229
	key_kbdillumup       = 230
	key_231              = 231
	key_232              = 232
	key_233              = 233
	key_234              = 234
	key_documents        = 235
	key_battery          = 236
	key_bluetooth        = 237
	key_wlan             = 238
	key_uwb              = 239
	key_unknown          = 240
	key_241              = 241
	key_242              = 242
	key_243              = 243
	key_244              = 244
	key_245              = 245
	key_246              = 246
	key_247              = 247
	key_248              = 248
	key_249              = 249
	key_250              = 250
	key_251              = 251
	key_252              = 252
	key_253              = 253
	key_254              = 254
	key_255              = 255
}

pub alias Keycode = int

pub c_keycode_mask :: 0x40000000

pub fn key_to_keycode(key Key, shift bool) Keycode {
	c :: int(key)
	if c >= 16 && c <= 25 {
		row :: if shift { 'QWERTYUIOP' } else { 'qwertyuiop' }
		return Keycode(row[c - 16])
	}
	if c >= 30 && c <= 38 {
		row :: if shift { 'ASDFGHJKL' } else { 'asdfghjkl' }
		return Keycode(row[c - 30])
	}
	if c >= 44 && c <= 50 {
		row :: if shift { 'ZXCVBNM' } else { 'zxcvbnm' }
		return Keycode(row[c - 44])
	}
	if c >= 2 && c <= 11 {
		row :: if shift { '!@#$%^&*()' } else { '1234567890' }
		return Keycode(row[c - 2])
	}
	sym := 0
	if key == .key_minus {
		sym = if shift { int(`_`) } else { int(`-`) }
	}
	if key == .key_equal {
		sym = if shift { int(`+`) } else { int(`=`) }
	}
	if key == .key_leftbrace {
		sym = if shift {
			int(`{`)
		} else { int(`[`) }
	}
	if key == .key_rightbrace {
		sym = if shift { int(`}`) } else { int(`]`) }
	}
	if key == .key_semicolon {
		sym = if shift { int(`:`) } else { int(`;`) }
	}
	if key == .key_apostrophe {
		sym = if shift { int(`"`) } else { int(`'`) }
	}
	if key == .key_grave {
		sym = if shift { int(`~`) } else { 96 } // 96 = backtick
	}
	if key == .key_backslash {
		sym = if shift { int(`|`) } else { 92 } // 92 = backslash
	}
	if key == .key_comma {
		sym = if shift { int(`<`) } else { int(`,`) }
	}
	if key == .key_dot {
		sym = if shift { int(`>`) } else { int(`.`) }
	}
	if key == .key_slash {
		sym = if shift { int(`?`) } else { int(`/`) }
	}
	if key == .key_space {
		sym = int(` `)
	}
	if key == .key_tab {
		sym = 9
	}
	if key == .key_enter || key == .key_kpenter {
		sym = 13
	}
	if key == .key_backspace {
		sym = 8
	}
	if key == .key_esc {
		sym = 27
	}
	if key == .key_delete {
		sym = 127
	}
	if sym != 0 {
		return Keycode(sym)
	}
	return Keycode(c_keycode_mask | c)
}

// key_from_code returns the `Key` of raw keycode `code` (`.key_none` if out of range).
pub fn key_from_code(code int) Key {
	if code < 0 || code > 255 {
		return .key_none
	}
	return Key(code)
}

pub enum MouseButton {
	mouse_none   = 0
	mouse_left   = 1
	mouse_middle = 2
	mouse_right  = 3
	mouse_x1     = 4
	mouse_x2     = 5
	mouse_6      = 6
	mouse_7      = 7
}

// Event represents one input event.
// `window` is an opaque source window id (e.g. `gfx` use `Window.id`), `0` == no window.
pub struct Event {
	type      EventType
	window    u32
	x         f32
	y         f32
	button    MouseButton // mouse events only
	keycode   Keycode // key events: symbol (filled by `Input.push` if `0`)
	key       Key // key events: physical key
	num       int // gamepad button/axis number, touch point id, display id, dropped path id or dropped file count
	pad       int // gamepad index (0-based) for `pad_*` events
	is_repeat bool // key events: a `key_down` of a held key, repeated by the keyboard auto-repeat
}

c_max_keys :: 256
c_max_buttons :: 8

@[params]
pub struct Config {
	event_queue_size int = 256
	allocator        mem.Allocator
}

pub struct Input {
	allocator mem.Allocator
	events    []Event
	heap      bool // `true` == allocated by `new`
	head      int
	count     int
	keys      [256]bool // held, indexed by evdev keycode
	keys_p    [256]bool // pressed since `new_frame`
	keys_r    [256]bool // released since `new_frame`
	btns      [8]bool // held, indexed by mouse button
	btns_p    [8]bool
	btns_r    [8]bool
	px        f32 // pointer position, window pixels
	py        f32
	wx        f32 // scroll steps accumulated since `new_frame`
	wy        f32
}

// make returns a by-value `Input`, with its event queue allocated.
// See also: new
pub fn make(c Config) !Input {
	alloc :: __pick_allocator(c.allocator, context.@allocator)
	size := c.event_queue_size
	if size < 1 {
		size = 1
	}
	return Input{
		allocator: alloc
		events:    []Event{len: size, @allocator: alloc}
		heap:      false
	}
}

// new returns a heap allocated `Input`, with its event queue allocated.
// See also: make
pub fn new(c Config) !&Input {
	i :: make(c)!
	return &Input{
		...i
		heap:       true
		@allocator: i.allocator
	}
}

// free releases the event queue, and the `Input` itself if `new` was used to allocate it.
pub fn (i &Input) free() {
	i.events.free()
	if i.heap {
		i.allocator.free(i)
	}
}

// push pushes `ev` to the event queue and update device state.
pub fn (i &Input) push(ev Event) {
	if (ev.type == .key_down || ev.type == .key_up) && ev.keycode == 0 {
		ev.keycode = key_to_keycode(ev.key, i.shift_down())
	}
	i.apply_state(ev)
	if ev.type == .mouse_move && i.count > 0 {
		tail :: (i.head + i.count - 1) % i.events.len
		if i.events[tail].type == .mouse_move && i.events[tail].window == ev.window {
			i.events[tail].x = ev.x
			i.events[tail].y = ev.y
			return
		}
	}
	if i.count >= i.events.len {
		return
	}
	i.events[(i.head + i.count) % i.events.len] = ev
	i.count++
}

fn (i &Input) apply_state(ev Event) {
	if ev.type == .mouse_move {
		i.px = ev.x
		i.py = ev.y
		return
	}
	if ev.type == .mouse_down || ev.type == .mouse_up {
		i.px = ev.x
		i.py = ev.y
		b :: int(ev.button)
		if b < 0 || b >= c_max_buttons {
			return
		}
		if ev.type == .mouse_down {
			if !i.btns[b] {
				i.btns_p[b] = true
			}
			i.btns[b] = true
		} else {
			if i.btns[b] {
				i.btns_r[b] = true
			}
			i.btns[b] = false
		}
		return
	}
	if ev.type == .key_down || ev.type == .key_up {
		k :: int(ev.key)
		if k < 0 || k >= c_max_keys {
			return
		}
		if ev.type == .key_down {
			if !i.keys[k] && !ev.is_repeat {
				i.keys_p[k] = true
			}
			i.keys[k] = true
		} else {
			if i.keys[k] {
				i.keys_r[k] = true
			}
			i.keys[k] = false
		}
		return
	}
	if ev.type == .scroll {
		i.wx += ev.x
		i.wy += ev.y
	}
}

// poll polls the event queue for popping next pending event into `e`. Returns `false` if none is pending.
pub fn (i &Input) poll(e &Event) bool {
	if i.count == 0 {
		return false
	}
	e.type = i.events[i.head].type
	e.window = i.events[i.head].window
	e.x = i.events[i.head].x
	e.y = i.events[i.head].y
	e.button = i.events[i.head].button
	e.keycode = i.events[i.head].keycode
	e.key = i.events[i.head].key
	e.num = i.events[i.head].num
	e.pad = i.events[i.head].pad
	e.is_repeat = i.events[i.head].is_repeat
	i.head = (i.head + 1) % i.events.len
	i.count--
	return true
}

// reserve grows the event queue to fit at least `count` more events.
pub fn (i &Input) reserve(count int) {
	if i.events.len - i.count >= count {
		return
	}
	events := []Event{len: i.count + count, @allocator: i.allocator}
	for k := 0; k < i.count; k++ {
		events[k] = i.events[(i.head + k) % i.events.len]
	}
	i.events.free()
	i.events = events
	i.head = 0
}

// pending returns the number of queued events.
pub fn (i &Input) pending() int {
	return i.count
}

// clear empties the event queue.
pub fn (i &Input) clear() {
	i.head = 0
	i.count = 0
}

// drop_window removes every queued event of window id `window`.
pub fn (i &Input) drop_window(window u32) {
	kept := 0
	for k := 0; k < i.count; k++ {
		ev :: i.events[(i.head + k) % i.events.len]
		if ev.window == window {
			continue
		}
		i.events[(i.head + kept) % i.events.len] = ev
		kept++
	}
	i.count = kept
}

// new_frame resets combined states like `key_pressed`/`key_released`, `button_pressed`/`button_released` and the scroll accumulators.
// Call once per frame, before pushing frame events.
pub fn (i &Input) new_frame() {
	for k := 0; k < c_max_keys; k++ {
		i.keys_p[k] = false
		i.keys_r[k] = false
	}
	for b := 0; b < c_max_buttons; b++ {
		i.btns_p[b] = false
		i.btns_r[b] = false
	}
	i.wx = 0.0
	i.wy = 0.0
}

// key_down returns `true` if `key` is held.
pub fn (i &Input) key_down(key Key) bool {
	return i.keys[int(key) & 0xff]
}

// key_pressed returns `true` if `key` went down since `new_frame`.
pub fn (i &Input) key_pressed(key Key) bool {
	return i.keys_p[int(key) & 0xff]
}

// key_released returns `true` if `key` went up since `new_frame`.
pub fn (i &Input) key_released(key Key) bool {
	return i.keys_r[int(key) & 0xff]
}

// button_down returns `true` if mouse `button` is held.
pub fn (i &Input) button_down(button MouseButton) bool {
	return i.btns[int(button) & 0x7]
}

// button_pressed returns `true` if mouse `button` went down since `new_frame`.
pub fn (i &Input) button_pressed(button MouseButton) bool {
	return i.btns_p[int(button) & 0x7]
}

// button_released returns `true` if mouse `button` went up since `new_frame`.
pub fn (i &Input) button_released(button MouseButton) bool {
	return i.btns_r[int(button) & 0x7]
}

// pointer_x returns the pointer x of the last mouse event in window local pixels.
pub fn (i &Input) pointer_x() f32 {
	return i.px
}

// pointer_y returns the pointer y of the last mouse event in window local pixels.
pub fn (i &Input) pointer_y() f32 {
	return i.py
}

// wheel_x returns the horizontal scroll steps accumulated since `new_frame`.
pub fn (i &Input) wheel_x() f32 {
	return i.wx
}

// wheel_y returns the vertical scroll steps accumulated since `new_frame`.
pub fn (i &Input) wheel_y() f32 {
	return i.wy
}

// shift_down returns `true` while either shift key is held.
pub fn (i &Input) shift_down() bool {
	return i.key_down(.key_leftshift) || i.key_down(.key_rightshift)
}

// ctrl_down returns `true` while either ctrl key is held.
pub fn (i &Input) ctrl_down() bool {
	return i.key_down(.key_leftctrl) || i.key_down(.key_rightctrl)
}

// alt_down returns `true` while either alt key is held.
pub fn (i &Input) alt_down() bool {
	return i.key_down(.key_leftalt) || i.key_down(.key_rightalt)
}

// send_key pushes a programmatic `key_down`/`key_up` for `key`.
pub fn (i &Input) send_key(key Key, down bool) {
	t :: if down { EventType.key_down } else { .key_up }
	i.push(Event{
		type: t
		key:  key
	})
}

// send_mouse_move pushes a programmatic pointer move to (`x`, `y`).
pub fn (i &Input) send_mouse_move(x f32, y f32) {
	i.push(Event{
		type: .mouse_move
		x:    x
		y:    y
	})
}

// send_mouse_button pushes a programmatic press/release of mouse `button` at the current pointer position.
pub fn (i &Input) send_mouse_button(button MouseButton, down bool) {
	t :: if down { EventType.mouse_down } else { .mouse_up }
	i.push(Event{
		type:   t
		x:      i.px
		y:      i.py
		button: button
	})
}

// send_scroll pushes a programmatic scroll of (`x`, `y`) steps.
pub fn (i &Input) send_scroll(x f32, y f32) {
	i.push(Event{
		type: .scroll
		x:    x
		y:    y
	})
}
