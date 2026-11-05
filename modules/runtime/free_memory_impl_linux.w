// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

fn free_memory_impl() !usize {
	$if @d.cross {
		return error('free_memory: not implemented')
	} $else {
		page_size := c_sysconf(c_sc_pagesize)
		c_errno_1 :: errno
		if page_size == -1 {
			return error('free_memory: `C.sysconf(C._SC_PAGESIZE)` return error code = ${c_errno_1}'@error)
		}
		av_phys_pages := c_sysconf(c_sc_avphys_pages)
		c_errno_2 :: errno
		if av_phys_pages == -1 {
			return error('free_memory: `C.sysconf(C._SC_AVPHYS_PAGES)` return error code = ${c_errno_2}'@error)
		}
		return usize(page_size) * usize(av_phys_pages)
	}
}
