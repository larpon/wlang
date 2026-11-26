// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// ProgramMetaData is for collecting program wide information for stats and queries
pub struct ProgramMetaData {
	modules []string // files of modules the program `@import`s
}

// clone returns a copy of `m` allocated via `al`.
pub fn (m ProgramMetaData) clone(al mem.Allocator) ProgramMetaData {
	modules := []string{cap: m.modules.len, @allocator: al}
	for f in m.modules {
		modules << f.clone(al)
	}
	return ProgramMetaData{
		modules: modules
	}
}

// free frees `m`, allocated via `al` (see `clone`).
pub fn (m &ProgramMetaData) free(al mem.Allocator) {
	alloc :: __pick_allocator(al, context.@allocator)
	for f in m.modules {
		if f.len > 0 {
			alloc.free(f.str)
		}
	}
	m.modules.free()
}
