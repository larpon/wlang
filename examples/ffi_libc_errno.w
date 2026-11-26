// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// errno.w demo the `$foreign <lib> fn '<getter>'` syntax.
libc :: $system_library 'libc'
$c libc {
	#include <errno.h>
	#include <fcntl.h>
}

$if @os.linux {
	errno :int: $foreign libc fn '__errno_location'
} $else $if @os.android {
	errno :int: $foreign libc fn '__errno'
} $else $if @os.macos {
	errno :int: $foreign libc fn '__error'
} $else $if @os.windows {
	errno :int: $foreign libc fn '_errno'
}

fn open(path &char, flags int) int $foreign libc

errno = 0
println(errno) // 0
fd := open(c'/no/such/path/please/xyzzy', 0)
println(fd) // -1 (failure)
println(errno) // 2 (ENOENT) on linux/macos

errno = 0
println(errno) // 0
