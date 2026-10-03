// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import os

// used_memory retrieves the current physical memory usage of the process.
pub fn used_memory() !u64 {
	buffer := [1024]u8{}
	pc := &buffer[0]
	// see https://man7.org/linux/man-pages/man5/proc_pid_stat.5.html for a detailed description of the format.
	// Here is an example:
	// 699989 (test_program) R 178038 699989 178038 34816 699989 0 102 0 0 0 0 0 0 0 20 0 1 0 84188763 5726208 129 18446744073709551615 93824992239616 93824992257073 140737488345056 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0 93824992275088 93824992276672 93824992280576 140737488346201 140737488346221 140737488346221 140737488351211 0
	// => read the file in the fixed buffer, search to after the `)` to skip the variable name part, then scan till the `129` RSS value, and then convert it from pages to bytes.
	f := os.vfopen('/proc/self/stat', 'r', mem.default_allocator())!
	defer {
		os.fclose(f)
	}
	read := int(os.fread(pc, usize(1), usize(buffer.len), f))
	if read <= 0 {
		return error('could not read from /proc/self/stat')
	}
	c := 0
	// scan to after the process name (`comm`) field:
	for c < buffer.len && *pc != `)` {
		pc++
		c++
	}
	spaces := 0
	// the following fields, are space separated numbers, skip past them to the `rss` field:
	for c < buffer.len && spaces < 22 {
		if *pc == ` ` {
			spaces++
		}
		pc++
		c++
	}
	ndigits := 0
	// scan till the end of the `rss` field:
	for c < buffer.len && *(pc + ndigits) != ` ` {
		ndigits++
		c++
	}
	rss_pages := string{str: pc, len: u32(ndigits)}.u64()
	page_size := c_sysconf(c_sc_pagesize)
	return u64(rss_pages * u64(page_size))
}
