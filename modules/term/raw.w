// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$if @os.windows {
	fn GetConsoleMode(h &void, mode &u32) int $foreign kernel32

	fn SetConsoleMode(h &void, mode u32) int $foreign kernel32

	fn _kbhit() int $foreign crt

	fn _getch() int $foreign crt
} $else {
	fn c_tcgetattr(fd int, termios_p &void) int $foreign libc 'tcgetattr'

	fn c_tcsetattr(fd int, optional_actions int, termios_p &void) int $foreign libc 'tcsetattr'

	fn c_cfmakeraw(termios_p &void) $foreign libc 'cfmakeraw'

	fn c_poll(fds &void, nfds u64, timeout int) int $foreign libc 'poll'

	fn c_read(fd int, buf &void, count usize) isize $foreign libc 'read'
}

c_termios_size :: 256 // bytes reserved for a C `struct termios` should be enough for all supported OSes
c_termios_oflag_offset :: $if @os.macos || @os.ios { 8 } $else { 4 } // `tcflag_t` is `unsigned long` on macOS
c_opost :: 1 // `OPOST` output processing flag
c_std_input_handle :: -10 // `STD_INPUT_HANDLE`
c_enable_processed_input :: 0x1
c_enable_line_input :: 0x2
c_enable_echo_input :: 0x4
c_enable_virtual_terminal_processing :: 0x4

pub enum KeyCode {
	none
	char // printable byte in `Key.ch`, or letter with `Key.ctrl`
	enter
	escape
	backspace
	tab
	up
	down
	left
	right
	home
	end
	delete
}

pub struct Key {
	code KeyCode
	ch   u8 // byte of a `.char` key
	ctrl bool // `ch` was pressed with Ctrl
}

// RawMode is the terminal state saved by `enable_raw_mode`.
pub struct RawMode {
	saved      [c_termios_size]u8 // C `struct termios` on POSIX
	in_mode    u32 // console input mode on Windows
	out_mode   u32 // console output mode on Windows
	is_enabled bool
}

// enable_raw_mode switches stdin to raw mode and returns the previous state.
// In raw mode `read_key` gets each key press at once without echo.
// NOTE: Ctrl+C is read as a key
// NOTE: call `restore` on the returned `RawMode` before the program exits
pub fn enable_raw_mode() !RawMode {
	mode := RawMode{}
	$if @os.windows {
		input :: GetStdHandle(u32(c_std_input_handle))
		if GetConsoleMode(input, &mode.in_mode) == 0 {
			return error('term: stdin is not a console')
		}
		SetConsoleMode(input, mode.in_mode & ~u32(c_enable_processed_input | c_enable_line_input | c_enable_echo_input))
		output :: GetStdHandle(u32(c_std_output_handle))
		if GetConsoleMode(output, &mode.out_mode) != 0 {
			SetConsoleMode(output, mode.out_mode | u32(c_enable_virtual_terminal_processing))
		}
	} $else {
		if c_tcgetattr(0, &mode.saved[0]) != 0 {
			return error('term: stdin is not a terminal')
		}
		raw := mode.saved
		c_cfmakeraw(&raw[0])
		// keep output processing so `\n` still starts a new line
		oflag := &u32(&raw[c_termios_oflag_offset])
		oflag[0] = oflag[0] | u32(c_opost)
		if c_tcsetattr(0, 0, &raw[0]) != 0 {
			return error('term: can not set raw mode')
		}
	}
	mode.is_enabled = true
	return mode
}

// restore restores the terminal state saved in `m`.
pub fn (m &RawMode) restore() {
	if !m.is_enabled {
		return
	}
	$if @os.windows {
		SetConsoleMode(GetStdHandle(u32(c_std_input_handle)), m.in_mode)
		SetConsoleMode(GetStdHandle(u32(c_std_output_handle)), m.out_mode)
	} $else {
		c_tcsetattr(0, 0, &m.saved[0])
	}
	m.is_enabled = false
}

// read_key returns the next key press on stdin, or a `Key` with code `.none` if no key is pressed.
// read_key does not wait for a key.
// NOTE: stdin must be in raw mode (see `enable_raw_mode`)
pub fn read_key() Key {
	$if @os.windows {
		if _kbhit() == 0 {
			return Key{}
		}
		first :: _getch()
		if first == 0 || first == 0xE0 {
			return match _getch() {
				72 { Key{code: .up} }
				80 { Key{code: .down} }
				75 { Key{code: .left} }
				77 { Key{code: .right} }
				71 { Key{code: .home} }
				79 { Key{code: .end} }
				83 { Key{code: .delete} }
				else { Key{} }
			}
		}
		seq := []u8{len: 1, @allocator: context.temp_allocator}
		seq[0] = u8(first)
		return parse_key(seq)
	} $else {
		pollfd := [2]i32{} // C `struct pollfd`: `int fd`, `short events`, `short revents`
		events := &i16(&u8(&pollfd[1]))
		events[0] = i16(1) // `POLLIN`
		if c_poll(&pollfd[0], u64(1), 0) <= 0 {
			return Key{}
		}
		buf := [8]u8{}
		n :: int(c_read(0, &buf[0], usize(8)))
		if n <= 0 {
			return Key{}
		}
		seq := []u8{len: n, @allocator: context.temp_allocator}
		for i in 0..n {
			seq[i] = buf[i]
		}
		return parse_key(seq)
	}
}

// parse_key returns the key of the bytes `seq` that a terminal sends for one key press.
// It knows VT escape sequences of arrow keys, Home, End and Delete.
pub fn parse_key(seq []u8) Key {
	if seq.len == 0 {
		return Key{}
	}
	first :: seq[0]
	if first == u8(c_esc) {
		if seq.len >= 3 && (seq[1] == u8(`[`) || seq[1] == u8(`O`)) {
			return match seq[2] {
				u8(`A`) { Key{code: .up} }
				u8(`B`) { Key{code: .down} }
				u8(`C`) { Key{code: .right} }
				u8(`D`) { Key{code: .left} }
				u8(`H`) { Key{code: .home} }
				u8(`F`) { Key{code: .end} }
				u8(`3`) { Key{code: .delete} }
				else { Key{code: .escape} }
			}
		}
		return Key{code: .escape}
	}
	return match first {
		13, 10 { Key{code: .enter} }
		127, 8 { Key{code: .backspace} }
		9 { Key{code: .tab} }
		else {
			if first >= 1 && first <= 26 {
				Key{code: .char, ch: first + u8(`a`) - 1, ctrl: true}
			} else {
				Key{code: .char, ch: first}
			}
		}
	}
}
