// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

__stdin_glibc :&void: $foreign libc 'stdin'

__stdin_bsd :&void: $foreign libc '__stdinp'

fn c_isatty(fd int) int $foreign libc 'isatty'

fn _isatty(fd int) int $foreign crt

fn _setmode(fd int, mode int) int $foreign crt

pub c_stdin_fd :: 0
pub c_stdout_fd :: 1
pub c_stderr_fd :: 2

// TODO: needs a C header parser:
// C `<fcntl.h>` `_O_BINARY` on Windows
c_o_binary :: 0x8000

c_stdin_buf_size :: 4096

// stdin returns the C runtime's `FILE *stdin`.
pub fn stdin() &void {
	$if @os.linux || @os.wasm32_emcc {
		return __stdin_glibc
	} $else $if @os.android {
		return c_android_stdin()
	} $else $if @os.macos || @os.ios || @os.freebsd || @os.openbsd {
		return __stdin_bsd
	} $else $if @os.windows {
		set_stdin_binary()
		return __acrt_iob_func(0)
	}
	return nil
}

// set_stdin_binary switches standard input to binary mode on Windows, where the CRT opens it in text mode.
fn set_stdin_binary() {
	$if @os.windows {
		_setmode(c_stdin_fd, c_o_binary)
	}
}

// fd_read reads up to `n` bytes from file descriptor `fd` into `buf` and returns how many it read,
// `0` at the end of the input. It retries on `EINTR`.
pub fn fd_read(fd int, buf &u8, n int) !int {
	if n <= 0 {
		return 0
	}
	if fd == c_stdin_fd {
		set_stdin_binary()
	}
	perrno := errno_ptr()
	for {
		perrno[0] = 0
		$if @os.windows {
			r :: _read(fd, buf, u32(n))
			if r >= 0 {
				return r
			}
		} $else {
			r :: c_read(fd, buf, usize(n))
			if r >= 0 {
				return int(r)
			}
		}
		cerror :: perrno[0]
		if cerror != c_eintr {
			return error(posix_get_error_msg(cerror, context.error_allocator))
		}
	}
	return 0
}

// fd_read_full reads exactly `n` bytes from `fd` into `buf`. It errors if the input ends first.
pub fn fd_read_full(fd int, buf &u8, n int) ! {
	got := 0
	for got < n {
		r :: fd_read(fd, buf + got, n - got)!
		if r == 0 {
			return error('fd_read_full: input ended after ${got} of ${n} bytes'@error)
		}
		got = got + r
	}
}

// read_stdin returns everything on standard input until its end (allocated via `a`).
pub fn read_stdin(a mem.Allocator) ![]u8 {
	alloc :: __pick_allocator(a, context.@allocator)
	res := []u8{cap: c_stdin_buf_size, @allocator: alloc}
	for {
		if res.cap - res.len < c_stdin_buf_size {
			__array_ensure_cap(&res, res.cap * 2)
		}
		r :: fd_read(c_stdin_fd, &u8(res.data) + res.len, res.cap - res.len) or {
			res.free()
			return err
		}
		if r == 0 {
			break
		}
		res.len = res.len + r
	}
	return res
}

// get_line returns the next line of standard input without its line break (`\n` or `\r\n`), or
// `none` at the end of the input (allocated via `a`).
pub fn get_line(a mem.Allocator) ?string {
	alloc :: __pick_allocator(a, context.@allocator)
	line := []u8{@allocator: alloc}
	defer {
		line.free()
	}
	c := u8(0)
	got_any := false
	for {
		r :: fd_read(c_stdin_fd, &c, 1) or { 0 }
		if r == 0 {
			if !got_any {
				return none
			}
			break
		}
		got_any = true
		if c == `\n` {
			break
		}
		line << c
	}
	if line.len > 0 && line[line.len - 1] == `\r` {
		line.len = line.len - 1
	}
	return __bytes_to_string(line, alloc)
}

// input prints `prompt` to stdout, flushes it, and returns the next line of standard input.
pub fn input(prompt string, a mem.Allocator) ?string {
	fflush(stdout())
	print(prompt)
	return get_line(a)
}

// is_atty returns `true` if `fd` is a terminal.
pub fn is_atty(fd int) bool {
	$if @os.windows {
		return _isatty(fd) != 0
	} $else {
		return c_isatty(fd) != 0
	}
}
