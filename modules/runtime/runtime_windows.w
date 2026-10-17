// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import os

kernel32 :: $system_library 'kernel32'
$c kernel32 {
	#include <windows.h>
}

// NOTE: W port: `MEMORYSTATUS` and `SYSTEM_INFO` are declared with all their C fields (in C order).
struct MEMORYSTATUS {
	dwLength        u32
	dwMemoryLoad    u32
	dwTotalPhys     usize
	dwAvailPhys     usize
	dwTotalPageFile usize
	dwAvailPageFile usize
	dwTotalVirtual  usize
	dwAvailVirtual  usize
}

struct SYSTEM_INFO {
	wProcessorArchitecture      u16
	wReserved                   u16
	dwPageSize                  u32
	lpMinimumApplicationAddress &void
	lpMaximumApplicationAddress &void
	dwActiveProcessorMask       usize
	dwNumberOfProcessors        u32
	dwProcessorType             u32
	dwAllocationGranularity     u32
	wProcessorLevel             u16
	wProcessorRevision          u16
}

fn c_GlobalMemoryStatus(status &MEMORYSTATUS) $foreign kernel32 'GlobalMemoryStatus'

fn c_GetSystemInfo(info &SYSTEM_INFO) $foreign kernel32 'GetSystemInfo'

// nr_cpus returns the number of virtual CPU cores found on the system.
pub fn nr_cpus() int {
	sinfo := SYSTEM_INFO{}
	c_GetSystemInfo(&sinfo)
	nr := int(sinfo.dwNumberOfProcessors)
	if nr == 0 {
		nop :: os.getenv('NUMBER_OF_PROCESSORS', mem.default_allocator()) or { ''.clone(mem.default_allocator()) }
		nr = nop.int()
		if nop.len > 0 {
			mem.default_allocator().free(nop.str)
		}
	}
	return nr
}

// total_memory returns total physical memory found on the system.
pub fn total_memory() !usize {
	memory_status := MEMORYSTATUS{}
	c_GlobalMemoryStatus(&memory_status)
	return memory_status.dwTotalPhys
}

// free_memory returns free physical memory found on the system.
pub fn free_memory() !usize {
	memory_status := MEMORYSTATUS{}
	c_GlobalMemoryStatus(&memory_status)
	return memory_status.dwAvailPhys
}
