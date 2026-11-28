// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
libc :: $system_library 'libc'
$c libc {
	// 32-bit Android has 64 bit `off_t` functions (`fseeko`, ...) from API level 24 only, older levels keep 32 bit
	#if !(defined(__ANDROID__) && !defined(__LP64__) && __ANDROID_API__ < 24)
	#define _FILE_OFFSET_BITS 64
	#endif
	#include <unistd.h>
	#include <fcntl.h>
	#ifndef _WIN32
	#include <sys/stat.h>
	#include <errno.h>
	#include <signal.h>
	#include <sys/wait.h>
	#endif
	$flag .ld -lc
}

crt :: $system_library 'msvcrt'
$c crt {
	#include <wchar.h>
	#include <direct.h>
	#include <io.h>
}

// Win32 kernel32 for `GetLongPathNameW` and environment strings
kernel32 :: $system_library 'kernel32'
$c kernel32 {
	#define WIN32_LEAN_AND_MEAN
	#include <windows.h>
	$flag .ld -lkernel32
}

// Get stdout, stderr constants, dynamically
__stdout_glibc :&void: $foreign libc 'stdout'
__stderr_glibc :&void: $foreign libc 'stderr'

__stdout_bsd :&void: $foreign libc '__stdoutp'
__stderr_bsd :&void: $foreign libc '__stderrp'

fn __acrt_iob_func(idx u32) &void $foreign crt

// NOTE: bionic exports the `stdin`/`stdout`/`stderr` data symbols from API level 23+ older ones have `__sF`.
// The `<stdio.h>` macros should pick the right one for `__ANDROID_API__` in C compiled code
libc_android_stdio :: $system_library 'libc'
$if @os.android {
	$c libc_android_stdio {
		#include <stdio.h>
		#define w_android_stdin() ((void*)stdin)
		#define w_android_stdout() ((void*)stdout)
		#define w_android_stderr() ((void*)stderr)
	}
}

fn c_android_stdin() &void $foreign libc_android_stdio 'w_android_stdin'

fn c_android_stdout() &void $foreign libc_android_stdio 'w_android_stdout'

fn c_android_stderr() &void $foreign libc_android_stdio 'w_android_stderr'

// stdout returns the C runtime's `FILE *stdout`.
pub fn stdout() &void {
	$if @os.linux || @os.wasm32_emcc {
		return __stdout_glibc
	} $else $if @os.android {
		return c_android_stdout()
	} $else $if @os.macos || @os.ios || @os.freebsd || @os.openbsd {
		return __stdout_bsd
	} $else $if @os.windows {
		return __acrt_iob_func(1)
	}
	return nil
}

// stderr returns the C runtime's `FILE *stderr`.
pub fn stderr() &void {
	$if @os.linux || @os.wasm32_emcc {
		return __stderr_glibc
	} $else $if @os.android {
		return c_android_stderr()
	} $else $if @os.macos || @os.ios || @os.freebsd || @os.openbsd {
		return __stderr_bsd
	} $else $if @os.windows {
		return __acrt_iob_func(2)
	}
	return nil
}

fn c_puts(s &char) int $foreign libc 'puts'

fn c_fflush(stream &void) int $foreign libc 'fflush'

fn crt_fflush(stream &void) int $foreign crt 'fflush'

// puts writes the string `s` and a trailing newline to stdout.
// ```w os.puts('Hello From W!'.str)```
// ```w os.puts(c'Hello From W!')```
pub fn puts(s &char) int {
	return c_puts(s)
}

// fflush flushes a stream, for example stdout or stderr.
// https://www.man7.org/linux/man-pages/man3/fflush.3.html
// ```w os.fflush(os.stderr())```
pub fn fflush(stream &void) int {
	$if @os.windows {
		return crt_fflush(stream)
	} $else {
		return c_fflush(stream)
	}
}

// `getenv`, `setenv`, `unsetenv`
$load './env.w'

// `os.execute`, `os.Result`
$load './exec.w'

// `os.read_file`, `os.read_bytes`, `os.write_file`, `os.write_bytes`, `os.vfopen`
$load './file.w'

// `os.stdin`, `os.fd_read`, `os.read_stdin`, `os.get_line`, `os.input`, `os.is_atty`
$load './stdin.w'

// `os.temp_dir`, `os.w_tmp_dir`, `os.is_dir`, `os.mkdir`, `os.real_path`, `os.join_path_single`, ...
$load './path.w'

// `os.fd_close`, `os.fd_write`, `os.fd_slurp`, `os.fd_read_string`, `os.fd_is_pending`
$load './fd.w'

// `os.Process`, `os.new_process`
$load './process.w'

// `os.run`, `os.RunConfig`, `os.RunResult`
$load './run.w'

// `os.shell_words`, `os.shell_text`, `os.ShellWordsConfig`
$load './shell.w'

$if @os.wasm32_emcc {
	// the home directory persists in the IndexedDB of the web page, see `persist_emscripten.js`
	$c libc {
		$flag .ld -lidbfs.js
		$flag .ld --js-library @code.dir/persist_emscripten.js
		$flag .ld -sDEFAULT_LIBRARY_FUNCS_TO_INCLUDE=w_os_em_persist
	}
}
