// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
libc :: $system_library 'libc'

// puts writes the `string` `s` and a trailing newline to stdout.
fn puts(s &char) int $foreign libc

