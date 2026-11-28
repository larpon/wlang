// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

libc :: $system_library 'libc'
$c libc {
	#include <unistd.h>
	$flag .ld -lc
}

$if @os.wasm32_emcc {
	// memory of W programs grows like on other systems. So in the browser with add a 8 MB stack like a Linux thread
	$c libc {
		$flag .ld -sALLOW_MEMORY_GROWTH=1
		$flag .ld -sSTACK_SIZE=8MB
	}
}

fn sleep(seconds u32) u32 $foreign libc

@[noreturn]
fn exit(status int) $foreign libc

// w_print_backtrace prints the call stack to `stderr` (or `logcat` on Android)
// NOTE: needs `-backtrace` to work
$if @os.android {
	liblog_backtrace :: $system_library 'liblog'
	$c liblog_backtrace {
		$flag .ld -llog
	}

	fn w_print_backtrace() $foreign liblog_backtrace
} $else {
	fn w_print_backtrace() $foreign libc
}

// __print_backtrace prints the call stack to stderr if the program is built with `-backtrace`.
fn __print_backtrace() {
	$if @d.__w_backtrace {
		w_print_backtrace()
	}
}

// __assert_failed reports a failed `assert` (rewritten by the CAT, `cat/assert.v`) and ends the program.
fn __assert_failed(loc string, fn_name string, src string, left string, right string, msg string) {
	eprint(loc)
	eprint(': FAIL: ')
	if fn_name != '' {
		eprint('fn ')
		eprint(fn_name)
		eprint(': ')
	}
	eprint('assert ')
	eprintln(src)
	if left != '' || right != '' {
		eprint('   left value: ')
		eprintln(left)
		eprint('  right value: ')
		eprintln(right)
	}
	if msg != '' {
		eprint('      message: ')
		eprintln(msg)
	}
	__print_backtrace()
	exit(1)
}

// fn puts(s &char) int $foreign libc

pub struct context {
	user_index      int = 0
	user_data       &void = nil
	@allocator      mem.Allocator = mem.default_allocator()
	temp_allocator  mem.Allocator = mem.default_temp_allocator()
	error_allocator mem.Allocator = mem.default_error_allocator()
}

pub fn (c context) test_method() int {
	return c.user_index + 1
}

// IError builtin error value `err` inside an `or { }`
pub struct IError {
	code    int
	message string
}

pub fn (e IError) msg() string {
	return e.message
}

@[params]
pub struct IErrorExtra {
	code int
}

// error builds an `IError` for, for example: `or { return error('boom') }` or `or { return error('oops', code: 3) }`.
@[inline]
pub fn error(message string, e IErrorExtra) IError {
	return IError{code: e.code, message: message}
}

fn __pick_allocator(a mem.Allocator, b mem.Allocator) mem.Allocator {
	return if a.on_alloc != nil { a } else { b }
}

// __heap_alloc allocates `size` bytes on the heap using `a` or `context.@allocator`.
// NOTE: it is used in the CAT as a desugar of `instance := &Type{}` to make it possible for the programmer to control
// *where* `Type` as allocated.
fn __heap_alloc(size int, a mem.Allocator) &void {
	alloc :: __pick_allocator(a, context.@allocator)
	return alloc.alloc(u64(size))
}

// __closure_free is `f.free()` of a fn value it frees captured variables of a closure.
// __closure_free is implemented by each backend at compile time.
fn __closure_free(f &void) {}

fn __closure_freed() {
	panic('closure called after it was freed')
}

$load './bool.w'
$load './int.w'

$load './rune.w'
$load './string.w'
$load './utf8.w'
$load './array.w'
$load './map.w'
$load './fmt.w'
$load './typeinfo.w'
$load './any.w'
$load './chan.w'
$load './wasi.w'

fn write(fd int, buf &void, count usize) isize $foreign libc

fn snprintf(buf &void, size usize, format &u8, val f64) int $foreign libc

// Fix for using `logcat` on Android. Disable with `-d android_no_log_redirect`
$if @os.android && !@d.android_no_log_redirect {
	liblog :: $system_library 'liblog'
	$c liblog {
		#include "@code.dir/android_log.h"
		$flag .ld -llog
	}

	fn w_android_log_write(fd int, buf &void, count usize) $foreign liblog
}

// __write_output writes `count` bytes of `buf` to stdout (`fd` `1`) or stderr (`fd` `2`).
fn __write_output(fd int, buf &void, count usize) {
	$if @os.android && !@d.android_no_log_redirect {
		w_android_log_write(fd, buf, count)
	} $else {
		write(fd, buf, count)
	}
}

// print writes `s` to stdout (fd 1).
pub fn print(s string) {
	__write_output(1, s.str, usize(s.len))
}

// println writes `s` plus a newline to stdout (fd 1).
pub fn println(s string) {
	__write_output(1, s.str, usize(s.len))
	nl :: '\n'
	__write_output(1, nl.str, usize(1))
}

// eprint writes `s` to stderr (fd 2).
pub fn eprint(s string) {
	__write_output(2, s.str, usize(s.len))
}

// eprintln writes `s` plus a newline to stderr (fd 2).
pub fn eprintln(s string) {
	__write_output(2, s.str, usize(s.len))
	nl :: '\n'
	__write_output(2, nl.str, usize(1))
}

// __panic_result_not_set panics with `err` of a `!` in `main`, which can not return it.
// NOTE: internal compiler use only
@[noreturn]
fn __panic_result_not_set(err IError) {
	panic('result not set (${err.msg()})')
}

// __panic_option_not_set panics with the `none` of a `!` in `main`, which can not return it.
// NOTE: internal compiler use only
@[noreturn]
fn __panic_option_not_set() {
	panic('option not set (none)')
}

@[noreturn]
pub fn panic(msg string) {
	eprintln('--- W panic ---')
	eprintln(msg)
	__print_backtrace()
	exit(1)
}

// arguments returns the command-line arguments passed to the program. The returned array is allocated via `a` (or `context.@allocator`).
// TODO:: fix and unify argc/argv handling somehow so e.g. cgen need not to generate it's own `arguments()` (they should
// be pure W) and the VM works as intended without much hackery :( cgen partly uses !defined `@d.__w_args` as a trigger...
pub fn arguments(a mem.Allocator) []string {
	alloc :: __pick_allocator(a, context.@allocator)
	res := []string{@allocator: alloc}
	raw := __program_args()
	$if @backend.wasm {
		raw = __wasi_args()
	}
	if raw.len > 0 {
		start := 0
		i := 0
		for i < int(raw.len) {
			if raw.str[i] == u8(10) {
				res << raw.substr(start, i, alloc)
				start = i + 1
			}
			i = i + 1
		}
		res << raw.substr(start, i, alloc)
	}
	return res
}

// __program_args returns the `-d __w_args` value (magically set by the CAT).
fn __program_args() string {
	return ''
}
