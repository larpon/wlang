// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// used_memory retrieves the current physical memory usage of the process.
// Note: implementation available only on Linux. Otherwise, returns 'used_memory: not implemented'.
pub fn used_memory() !u64 {
	return error('used_memory: not implemented')
}
