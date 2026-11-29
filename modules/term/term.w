// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// TODO: should this be part of the `gfx` module instead, since it has term rendering???
// Parts ported from V's module see examples/ports/v/LICENCE
$import mem
$import strings
$import os

libc :: $system_library 'libc'
$if @os.windows {
	$c libc {
		$flag .ld -lc
	}
} $else {
	// bionic does not declare `tcgetattr`, `poll` and `read` through other headers like glibc does
	$c libc {
		#include <termios.h>
		#include <poll.h>
		#include <unistd.h>
		#include <sys/ioctl.h>
		$flag .ld -lc
	}
}

crt :: $system_library 'msvcrt'
$c crt {
	#include <wchar.h>
	#include <direct.h>
	#include <io.h>
	#include <conio.h>
}

kernel32 :: $system_library 'kernel32'
$c kernel32 {
	#define WIN32_LEAN_AND_MEAN
	#include <windows.h>
	$flag .ld -lkernel32
}

fn c_getchar() int $foreign libc 'getchar'

fn c_fflush(stream &void) int $foreign libc 'fflush'

fn c_isatty(fd int) int $foreign libc 'isatty'

fn c_ioctl(fd int, request u64, arg &void) int $foreign libc 'ioctl'

fn c_nanosleep(req &void, rem &void) int $foreign libc 'nanosleep'

$if @os.windows {
	fn _isatty(fd int) int $foreign crt

	fn Sleep(ms u32) $foreign kernel32

	fn GetStdHandle(n u32) &void $foreign kernel32

	fn GetConsoleScreenBufferInfo(h &void, info &void) int $foreign kernel32
}

c_eof :: -1

// ESC (`0x1B`), the byte that starts every ANSI/VT control sequence.
c_esc :: 27

// Fallback terminal dimensions, used when the real size can not be queried.
c_default_columns :: 80
c_default_rows :: 25

// `ioctl` request code for "get window size". BSD/macOS encode it differently from Linux.
c_tiocgwinsz :: $if @os.macos || @os.ios || @os.freebsd || @os.openbsd {
	0x40087468
} $else {
	0x5413
}

// `GetStdHandle` selector for standard output on Windows (`STD_OUTPUT_HANDLE`, `(DWORD)-11`).
c_std_output_handle :: -11

// Coord is a terminal cell position, used by `set_cursor_position`.
pub struct Coord {
	x int
	y int
}

// Size is a terminal size in character cells, returned by `get_terminal_size`.
pub struct Size {
	cols int
	rows int
}

// FrameFn is a render `Loop` callback. It receives the current frame counter and returns
// `false` to stop the loop.
pub alias FrameFn = fn (frame u64) bool

// ColorFn is a color/format function (like `red` or `bold`) usable with `colorize`.
pub alias ColorFn = fn (s string, a mem.Allocator) string

// Loop drives a render callback at a fixed update interval. Unlike V's `term.ui`, whose frame
// rate is a (capped) integer fps, `interval_ms` is given directly in milliseconds and is not capped.

pub struct Loop {
	interval_ms i64 = 16 // time between frames; `0` runs as fast as possible
	frame_fn    FrameFn
}

// run drives `frame_fn` until it returns `false`, sleeping `interval_ms` between frames.
// run returns the number of frames that were drawn.
pub fn (l Loop) run() u64 {
	frame := u64(0)
	if l.frame_fn == nil {
		return frame
	}
	for {
		if !l.frame_fn(frame) {
			break
		}
		frame = frame + u64(1)
		if l.interval_ms > 0 {
			__sleep_ms(l.interval_ms)
		}
	}
	return frame
}

// __sleep_ms sleeps for `ms` milliseconds. term owns its timing so the render `Loop` does not
// depend on the `os` module for sleeping.
fn __sleep_ms(ms i64) {
	$if @os.windows {
		Sleep(u32(ms))
	} $else {
		alloc :: context.@allocator
		req :: alloc.alloc(u64(16)) // struct timespec: tv_sec, tv_nsec (pointer sized)
		defer {
			alloc.free(req)
		}
		psec := &isize(&u8(req))
		pnsec := &isize(&u8(req) + $sizeof(isize))
		psec[0] = isize(ms / 1000)
		pnsec[0] = isize(1000000 * (ms % 1000))
		// rem is nil: on EINTR the remaining time is not resumed, acceptable for frame pacing.
		c_nanosleep(req, nil)
	}
}

// is_atty returns `true` if file descriptor `fd` is connected to a terminal.
pub fn is_atty(fd int) bool {
	$if @os.windows {
		return _isatty(fd) != 0
	} $else {
		return c_isatty(fd) != 0
	}
}

// __env_eq returns `true` if the environment variable `key` is set and equals `val`.
fn __env_eq(key string, val string) bool {
	v := os.getenv(key) or {
		return false
	}
	defer {
		context.@allocator.free(v.str)
	}
	return v.len == val.len && v.starts_with(val)
}

// supports_escape_sequences returns `true` if escape sequences (colors) are allowed on `fd`.
// `W_COLORS=always`/`never` forces the result; `TERM=dumb` disables it.
pub fn supports_escape_sequences(fd int) bool {
	if __env_eq('W_COLORS', 'always') {
		return true
	}
	if __env_eq('W_COLORS', 'never') {
		return false
	}
	if __env_eq('TERM', 'dumb') {
		return false
	}
	$if @os.windows {
		if __env_eq('ConEmuANSI', 'ON') {
			return true
		}
		return is_atty(fd)
	} $else {
		return is_atty(fd)
	}
}

// can_show_color_on_stdout returns `true` if colors are allowed on stdout.
pub fn can_show_color_on_stdout() bool {
	return supports_escape_sequences(1)
}

// can_show_color_on_stderr returns `true` if colors are allowed on stderr.
pub fn can_show_color_on_stderr() bool {
	return supports_escape_sequences(2)
}

// __pad returns `s` surrounded by a single space on each side.
fn __pad(s string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	b := strings.new_builder(int(s.len) + 2, alloc)
	defer {
		b.free()
	}
	b.write_string(' ')
	b.write_string(s)
	b.write_string(' ')
	return b.clone(alloc)
}

// failed returns `s` as bold white on red, or `s` unchanged if colors are not allowed.
pub fn failed(s string, a mem.Allocator) string {
	if can_show_color_on_stdout() {
		return bg_red(bold(white(s, a), a), a)
	}
	return s
}

// ok_message returns `s` padded and colored green, or `s` unchanged if colors are not allowed.
pub fn ok_message(s string, a mem.Allocator) string {
	if can_show_color_on_stdout() {
		alloc :: __pick_allocator(a, context.@allocator)
		padded :: __pad(s, alloc)
		defer {
			alloc.free(padded.str)
		}
		return green(padded, alloc)
	}
	return s
}

// fail_message returns `s` padded and shown as bold white on red.
pub fn fail_message(s string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	padded :: __pad(s, alloc)
	r :: failed(padded, alloc)
	if r.str != padded.str {
		alloc.free(padded.str)
	}
	return r
}

// warn_message returns `s` padded and colored bright yellow, or `s` unchanged if colors are off.
pub fn warn_message(s string, a mem.Allocator) string {
	if can_show_color_on_stdout() {
		alloc :: __pick_allocator(a, context.@allocator)
		padded :: __pad(s, alloc)
		defer {
			alloc.free(padded.str)
		}
		return bright_yellow(padded, alloc)
	}
	return s
}

// colorize returns `cfn(s)` if colored stdout is supported, otherwise `s` unchanged.
pub fn colorize(cfn ColorFn, s string, a mem.Allocator) string {
	if can_show_color_on_stdout() {
		return cfn(s, a)
	}
	return s
}

// ecolorize returns `cfn(s)` if colored stderr is supported, otherwise `s` unchanged.
pub fn ecolorize(cfn ColorFn, s string, a mem.Allocator) string {
	if can_show_color_on_stderr() {
		return cfn(s, a)
	}
	return s
}

// strip_ansi returns `text` with any ANSI escape sequences removed.
pub fn strip_ansi(text string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	b := strings.new_builder(int(text.len), alloc)
	defer {
		b.free()
	}
	n :: int(text.len)
	i := 0
	for i < n {
		c :: text.str[i]
		if c == u8(c_esc) {
			i = i + 1
			if i >= n {
				break
			}
			c2 :: text.str[i]
			if c2 == u8(91) { // '[' CSI
				i = i + 1
				for i < n {
					d :: text.str[i]
					// parameter bytes: `;`, `?` and digits `0`..`9`
					if d == u8(59) || d == u8(63) || (d >= u8(48) && d <= u8(57)) {
						i = i + 1
						continue
					}
					break
				}
				if i < n {
					i = i + 1 // consume the final command byte
				}
			} else if c2 == u8(93) { // ']' OSC
				i = i + 1
				for i < n {
					d :: text.str[i]
					if d == u8(7) { // BEL terminates
						i = i + 1
						break
					}
					if d == u8(c_esc) { // ESC also terminates
						i = i + 1
						break
					}
					i = i + 1
				}
			} else {
				i = i + 1 // skip the single byte after ESC
			}
		} else {
			b.write_byte(c)
			i = i + 1
		}
	}
	return b.clone(alloc)
}

// imax returns the larger of `x` and `y`.
pub fn imax(x int, y int) int {
	if x > y {
		return x
	}
	return y
}

// __ceil_reps returns how many `unit`-sized pieces are needed to cover `n` cells.
fn __ceil_reps(n int, unit int) int {
	if unit <= 0 {
		return 0
	}
	return (n + unit - 1) / unit
}

// __div_line returns a line built by repeating `divider` and cutting it to exactly `cols` cells.
fn __div_line(divider string, cols int, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	if cols <= 0 {
		return ''.clone(alloc)
	}
	reps :: __ceil_reps(cols, int(divider.len)) + 1
	full :: divider.repeat(reps, alloc)
	defer {
		alloc.free(full.str)
	}
	return full.substr(0, cols, alloc)
}

// h_divider returns a horizontal divider line as wide as the terminal, made of `divider`.
// If `divider` is empty, a line of spaces is returned.
pub fn h_divider(divider string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	sz :: get_terminal_size(alloc)
	if divider.len > 0 {
		return __div_line(divider, sz.cols, alloc)
	}
	return __div_line(' ', sz.cols, alloc)
}

// header_left returns a divider line with `text` on the left, e.g. `==== TITLE =========`.
pub fn header_left(text string, divider string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	plain :: strip_ansi(text, alloc)
	defer {
		alloc.free(plain.str)
	}
	sz :: get_terminal_size(alloc)
	cols :: imax(1, sz.cols)
	relement :: if divider.len > 0 { divider } else { ' ' }
	hstart :: __div_line(relement, 4, alloc)
	defer {
		alloc.free(hstart.str)
	}
	remaining_cols :: imax(0, cols - (4 + 1 + int(plain.len) + 1))
	hend :: __div_line(relement, remaining_cols, alloc)
	defer {
		alloc.free(hend.str)
	}
	b := strings.new_builder(4 + int(text.len) + remaining_cols + 2, alloc)
	defer {
		b.free()
	}
	b.write_string(hstart)
	b.write_string(' ')
	b.write_string(text)
	b.write_string(' ')
	b.write_string(hend)
	return b.clone(alloc)
}

// header returns a divider line with `text` centered, e.g. `===== TEXT =====`.
pub fn header(text string, divider string, a mem.Allocator) string {
	if text.len == 0 {
		return h_divider(divider, a)
	}
	alloc :: __pick_allocator(a, context.@allocator)
	sz :: get_terminal_size(alloc)
	cols :: imax(1, sz.cols)
	tlen :: int(text.len)
	dlen :: int(divider.len)
	tlimit :: imax(1, if cols > tlen + 2 + 2 * dlen { tlen } else { cols - 3 - 2 * dlen })
	tlimit_aligned :: if (tlimit % 2) != (cols % 2) { tlimit + 1 } else { tlimit }
	tstart :: imax(0, (cols - tlimit_aligned) / 2)
	ln :: if dlen > 0 { __div_line(divider, cols, alloc) } else { __div_line(' ', cols, alloc) }
	defer {
		alloc.free(ln.str)
	}
	mid :: text.substr(0, tlimit, alloc)
	defer {
		alloc.free(mid.str)
	}
	b := strings.new_builder(cols + 2, alloc)
	defer {
		b.free()
	}
	if ln.len == 1 {
		b.write_string(ln)
		b.write_string(' ')
		b.write_string(mid)
		b.write_string(' ')
		b.write_string(ln)
		return b.clone(alloc)
	}
	left :: ln.substr(0, tstart, alloc)
	defer {
		alloc.free(left.str)
	}
	right :: ln.substr(tstart + tlimit + 2, cols, alloc)
	defer {
		alloc.free(right.str)
	}
	b.write_string(left)
	b.write_string(' ')
	b.write_string(mid)
	b.write_string(' ')
	b.write_string(right)
	return b.clone(alloc)
}

// __win_terminal_size returns the terminal size on Windows via the console screen buffer info.
fn __win_terminal_size(a mem.Allocator) Size {
	$if @os.windows {
		alloc :: __pick_allocator(a, context.@allocator)
		h :: GetStdHandle(u32(c_std_output_handle))
		buf :: alloc.alloc(u64(24)) // CONSOLE_SCREEN_BUFFER_INFO is 22 bytes
		defer {
			alloc.free(buf)
		}
		ok :: GetConsoleScreenBufferInfo(h, buf)
		if ok == 0 {
			return Size{cols: c_default_columns, rows: c_default_rows}
		}
		// srWindow SMALL_RECT: SHORT Left@10, Top@12, Right@14, Bottom@16
		pleft :: &i16(&u8(buf) + 10)
		ptop :: &i16(&u8(buf) + 12)
		pright :: &i16(&u8(buf) + 14)
		pbottom :: &i16(&u8(buf) + 16)
		cols :: int(pright[0]) - int(pleft[0]) + 1
		rows :: int(pbottom[0]) - int(ptop[0]) + 1
		if cols <= 0 || rows <= 0 {
			return Size{cols: c_default_columns, rows: c_default_rows}
		}
		return Size{cols: cols, rows: rows}
	} $else {
		return Size{cols: c_default_columns, rows: c_default_rows}
	}
}

// get_terminal_size returns the terminal size in columns and rows.
// If the size can not be queried (not a tty, or `TERM=dumb`), the default 80x25 is returned.
@[inline]
pub fn get_terminal_size(a mem.Allocator) Size {
	$if @os.windows {
		return __win_terminal_size(a)
	} $else {
		if !is_atty(1) || __env_eq('TERM', 'dumb') {
			return Size{cols: c_default_columns, rows: c_default_rows}
		}
		alloc :: __pick_allocator(a, context.@allocator)
		buf :: alloc.alloc(u64(8)) // struct winsize: 4 x u16
		defer {
			alloc.free(buf)
		}
		c_ioctl(1, u64(c_tiocgwinsz), buf)
		prows :: &u16(&u8(buf))
		pcols :: &u16(&u8(buf) + 2)
		rows :: int(prows[0])
		cols :: int(pcols[0])
		if cols <= 0 || rows <= 0 {
			return Size{cols: c_default_columns, rows: c_default_rows}
		}
		return Size{cols: cols, rows: rows}
	}
}

// clear clears the terminal screen and homes the cursor. Returns `false` if not a tty.
pub fn clear() bool {
	if !is_atty(1) {
		return false
	}
	if __env_eq('TERM', 'dumb') {
		return false
	}
	print('\x1b[2J\x1b[H')
	return true
}

// flush_stdout flushes the C runtime's `stdout`.
// TODO: does W not have `flush_stdout()`??
fn flush_stdout() {
	c_fflush(os.stdout())
}

// input_character gives back a single character, read from the standard input.
// It returns -1 on error (if the input is finished (EOF), on a broken pipe etc).
// TODO: should this be in builtin `input_character()` like in V?
pub fn input_character() int {
	ch :: c_getchar()
	if ch == c_eof {
		return -1
	}
	return ch
}

$load './colors.w'
$load './control.w'
$load './utf8.w'
$load './raw.w'
$load './password.w'
