// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

libc :: $system_library 'libc'

fn sleep(seconds u32) u32 $foreign libc

fn alloc(size usize) &void {
	return mem.malloc(size)
}

fn dealloc(ptr &void) {
	mem.free(ptr)
}

fn exit(status int) $foreign libc

struct Pop {
  gg u8// TODO: = 255
}
