// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os

c_termios_lflag_offset :: $if @os.macos || @os.ios { 24 } $else { 12 } // `c_lflag` of C `struct termios`, `tcflag_t` is `unsigned long` on macOS
c_termios_echo :: 0x8 // `ECHO` local mode flag

// read_password prints `prompt` and returns next line of stdin without echoing and without line break.
// This is useful for letting users input sensitive data into programs running in the terminal.
// NOTE: if stdin is not a terminal the line is read as is, this is useful if a password is "piped" in
pub fn read_password(prompt string, a mem.Allocator) !string {
	alloc :: __pick_allocator(a, context.@allocator)
	print(prompt)
	flush_stdout()
	is_echo_off := false
	saved := [c_termios_size]u8{}
	saved_mode := u32(0)
	$if @os.windows {
		input :: GetStdHandle(u32(c_std_input_handle))
		if GetConsoleMode(input, &saved_mode) != 0 {
			is_echo_off = SetConsoleMode(input, saved_mode & ~u32(c_enable_echo_input)) != 0
		}
	} $else {
		if c_tcgetattr(0, &saved[0]) == 0 {
			quiet := saved
			lflag := &u32(&quiet[c_termios_lflag_offset])
			lflag[0] = lflag[0] & ~u32(c_termios_echo)
			is_echo_off = c_tcsetattr(0, 0, &quiet[0]) == 0
		}
	}
	defer {
		if is_echo_off {
			$if @os.windows {
				SetConsoleMode(GetStdHandle(u32(c_std_input_handle)), saved_mode)
			} $else {
				c_tcsetattr(0, 0, &saved[0])
			}
		}
		println('')
	}
	line :: os.get_line(alloc) or { return error('term: read_password: stdin ended before a line') }
	return line
}
