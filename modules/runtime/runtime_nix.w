// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

libc :: $system_library 'libc'
$c libc {
	#include <unistd.h>
	#include <errno.h>
}

$if @os.linux || @os.wasm32_emcc {
	errno :int: $foreign libc fn '__errno_location'
} $else $if @os.android {
	errno :int: $foreign libc fn '__errno'
} $else $if @os.macos || @os.ios || @os.freebsd || @os.openbsd {
	errno :int: $foreign libc fn '__error'
}

// NOTE: W port: V reads these `sysconf` keys from `<unistd.h>` (`C._SC_PAGESIZE`, ...)
$if @os.macos || @os.ios {
	c_sc_nprocessors_onln :: 58
	c_sc_pagesize :: 29
	c_sc_phys_pages :: 200
} $else $if @os.freebsd {
	c_sc_nprocessors_onln :: 58
	c_sc_pagesize :: 47
	c_sc_phys_pages :: 121
} $else $if @os.openbsd {
	c_sc_nprocessors_onln :: 503
	c_sc_pagesize :: 28
	c_sc_phys_pages :: 500
} $else $if @os.android {
	c_sc_nprocessors_onln :: 0x61
	c_sc_pagesize :: 0x27
	c_sc_phys_pages :: 0x62
	c_sc_avphys_pages :: 0x63
} $else {
	c_sc_nprocessors_onln :: 84
	c_sc_pagesize :: 30
	c_sc_phys_pages :: 85
	c_sc_avphys_pages :: 86
}

fn c_sysconf(name i32) isize $foreign libc 'sysconf' // C `long`

// nr_cpus returns the number of virtual CPU cores found on the system.
pub fn nr_cpus() int {
	return int(c_sysconf(c_sc_nprocessors_onln))
}

// total_memory returns total physical memory found on the system.
pub fn total_memory() !usize {
	page_size := c_sysconf(c_sc_pagesize)
	c_errno_1 :: errno
	if page_size == -1 {
		return error('total_memory: `C.sysconf(C._SC_PAGESIZE)` return error code = ${c_errno_1}'@error)
	}
	phys_pages := c_sysconf(c_sc_phys_pages)
	c_errno_2 :: errno
	if phys_pages == -1 {
		return error('total_memory: `C.sysconf(C._SC_PHYS_PAGES)` return error code = ${c_errno_2}'@error)
	}
	return usize(page_size) * usize(phys_pages)
}

// free_memory returns free physical memory found on the system.
// NOTE: implementation available only on Linux and
// Windows. Otherwise, returns 'free_memory: not implemented'.
pub fn free_memory() !usize {
	return free_memory_impl()!
}
