// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
libc :: $system_library 'libc'

// puts writes the `string` `s` and a trailing newline to stdout.
fn puts(s &char) int $foreign libc

// fflush flushes a stream.
// https://www.man7.org/linux/man-pages/man3/fflush.3.html
fn fflush(stream &void) int $foreign libc
