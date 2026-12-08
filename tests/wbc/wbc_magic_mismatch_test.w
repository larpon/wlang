// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w.bytecode.vm
$import w.bytecode.wbc
$import w.types

fn test_magic_mismatch() {
	bad := []u8{len: 64, init: 0}
	defer {
		bad.free()
	}
	ts := types.new_types()
	memory := vm.new_memory(ts)
	defer {
		memory.shutdown()
		memory.allocator.free(memory)
		ts.free()
	}
	_ := wbc.load(bad, memory) or { return }
	assert false, 'expected error on bad magic'
}
