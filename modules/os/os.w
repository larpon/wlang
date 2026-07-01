// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

libc :: $system_library 'libc'
$c libc {
	$flag .ld -lc
}

crt :: $system_library 'msvcrt'
$c crt {
	$flag .ld -lmsvcrt
}

// Get stdout, stderr constants, dynamically
__stdout_glibc :&void: $foreign libc 'stdout'
__stderr_glibc :&void: $foreign libc 'stderr'

__stdout_bsd :&void: $foreign libc '__stdoutp'
__stderr_bsd :&void: $foreign libc '__stderrp'

fn __acrt_iob_func(idx u32) &void $foreign crt

// stdout returns the C runtime's `FILE *stdout`.
fn stdout() &void {
	$if @os.linux || @os.android {
		return __stdout_glibc
	} $else $if @os.macos || @os.freebsd || @os.openbsd {
		return __stdout_bsd
	} $else $if @os.windows {
		return __acrt_iob_func(1)
	}
	return nil
}

// stderr returns the C runtime's `FILE *stderr`.
fn stderr() &void {
	$if @os.linux || @os.android {
		return __stderr_glibc
	} $else $if @os.macos || @os.freebsd || @os.openbsd {
		return __stderr_bsd
	} $else $if @os.windows {
		return __acrt_iob_func(2)
	}
	return nil
}

// puts writes the string `s` and a trailing newline to stdout.
// ```w os.puts('Hello From W!'.str)```
// ```w os.puts(c'Hello From W!')```
fn puts(s &char) int $foreign libc

// fflush flushes a stream, for example stdout or stderr.
// https://www.man7.org/linux/man-pages/man3/fflush.3.html
// ```w os.fflush(os.stderr())```
fn fflush(stream &void) int $foreign libc

// `getenv`, `setenv`, `unsetenv`
$load './env.w'

// `os.execute`, `os.Result`
$load './exec.w'

// `os.read_file`, `os.read_bytes`, `os.write_file`, `os.write_bytes`, `os.vfopen`
$load './file.w'

// `os.temp_dir`, `os.w_tmp_dir`, `os.is_dir`, `os.mkdir`, `os.real_path`, `os.join_path_single`, ...
$load './path.w'
