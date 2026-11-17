// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// libc memory map (`mmap`) wrap so `<sys/mman.h>` can be in- and excluded more easily

libc_map :: $system_library 'libc'
$c libc_map {
	#include <sys/mman.h>
}

pub c_map_read :: 0x1 // `PROT_READ`
pub c_map_write :: 0x2 // `PROT_WRITE`
pub c_map_exec :: 0x4 // `PROT_EXEC`
pub c_map_shared :: 0x1 // `MAP_SHARED`
pub c_map_private :: 0x2 // `MAP_PRIVATE`
pub c_map_anonymous :: $if @os.linux || @os.android { 0x20 } $else { 0x1000 } // `MAP_ANONYMOUS`

$if !@os.windows {
	fn c_mmap(addr &void, size usize, protection int, flags int, fd int, offset isize) &void $foreign libc_map 'mmap' // `off_t` is a C `long`

	fn c_mprotect(addr &void, size usize, protection int) int $foreign libc_map 'mprotect'

	fn c_munmap(addr &void, size usize) int $foreign libc_map 'munmap'
}

// map_pages maps `size` bytes of `fd` from `offset` taking `flags` into account.
// map_pages returns address of the pages, or `nil` on failure.
pub fn map_pages(size usize, protection int, flags int, fd int, offset i64) &void {
	$if @os.windows {
		$error('`mem.map_pages`, `mem.protect_pages` and `mem.unmap_pages` are not supported on Windows')
	} $else {
		pages := c_mmap(nil, size, protection, flags, fd, isize(offset))
		if usize(pages) == ~usize(0) {
			return nil
		}
		return pages
	}
}

// protect_pages sets protection of `size` bytes of pages at `addr` and returns `true` if it is set.
pub fn protect_pages(addr &void, size usize, protection int) bool {
	$if @os.windows {
		$error('`mem.map_pages`, `mem.protect_pages` and `mem.unmap_pages` are not supported on Windows')
	} $else {
		return c_mprotect(addr, size, protection) == 0
	}
}

// unmap_pages unmaps `size` bytes of pages at `addr` and returns `true` if they are unmapped.
pub fn unmap_pages(addr &void, size usize) bool {
	$if @os.windows {
		$error('`mem.map_pages`, `mem.protect_pages` and `mem.unmap_pages` are not supported on Windows')
	} $else {
		return c_munmap(addr, size) == 0
	}
}
