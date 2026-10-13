// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module target

import w
import w.types

// DataLayout describes the ABI (native sizes/alignment/offsets) of a compilation target.
//
// It is the single source of truth for how W values are laid out *in memory*
// (e.g array element buffers, struct fields, etc. basically anything reached through a raw pointer).
// NOTE: it does NOT describe the bytecode VM's `Value` representation
pub struct DataLayout {
pub:
	pointer_size  u8 = 8
	pointer_align u8 = 8
pub mut:
	// Layout of builtin `array`/`map` types. `0` means "not set yet".
	array_size  int
	array_align int
	map_size    int
	map_align   int
	foreign     map[string]CLayout // Layout declared by `@[foreign: <lib>; size: <bytes>]`, key: `<scope_id>.<ident>`
}

// CLayout is the C-ABI layout of a `@[foreign]` type declared via `@[foreign: <lib>; size: <bytes>; align: <bytes>]`.
// NOTE: `align` is `0` it was NOT declared
pub struct CLayout {
pub:
	size  int
	align int
}

// c_layout returns the declared layout of a `@[foreign]` type `t`, or `none`.
pub fn (dl DataLayout) c_layout(t types.Type) ?CLayout {
	if dl.foreign.len == 0 {
		return none
	}
	key := match t {
		types.Struct { '${t.scope_id}.${t.ident}' }
		types.Union { '${t.scope_id}.${t.ident}' }
		else { return none }
	}
	return dl.foreign[key] or { return none }
}

// set_builtin_types sets the layout of the builtin `array`/`map` types.
pub fn (mut dl DataLayout) set_builtin_types(array_rec types.Type, map_rec types.Type) {
	dl.array_size = dl.size_of(array_rec)
	dl.array_align = dl.align_of(array_rec)
	dl.map_size = dl.size_of(map_rec)
	dl.map_align = dl.align_of(map_rec)
}

// host_64 is the default for a 64-bit host (LP64-ish: pointer/isize/usize/i64 = 8 bytes, `int`/`i32` = 4, natural alignment).
// It matches, or should match the V/C layout `cmd/wlang` is built against.
// Others are:
// - ILP32 (32-bit Unix/Windows?)
// - LP64  (64-bit Unix/macOS) <- host_64 is this
// - LLP64 (64-bit Windows)
pub const host_64 = DataLayout{}

// ilp32 is the layout of a 32-bit target (pointer/isize/usize = 4 bytes, `i64`/`f64` = 8, natural alignment).
pub const ilp32 = DataLayout{
	pointer_size:  4
	pointer_align: 4
}

// arches are the `--arch` target architectures.
pub const arches = [w.c_arch_amd64, w.c_arch_arm64, w.c_arch_arm32, w.c_arch_i386]

// host_arch returns the `--arch` name of the architecture this compiler runs on, or `''` if unknown.
pub fn host_arch() string {
	$if amd64 {
		return w.c_arch_amd64
	} $else $if arm64 {
		return w.c_arch_arm64
	} $else $if arm32 {
		return w.c_arch_arm32
	} $else $if i386 {
		return w.c_arch_i386
	}
	return ''
}

// host returns the data layout of the host `cmd/wlang` runs on.
pub fn host() DataLayout {
	// `$if x32` follows V's `-m64` flag, not the pointer size of the C compiler
	if sizeof(voidptr) == 4 {
		return ilp32
	}
	return host_64
}

// for_target returns the data layout of the `--os`/`--arch` target, empty values are the host's.
pub fn for_target(target_os string, target_arch string) DataLayout {
	if target_os == w.c_os_wasm32_emcc {
		return ilp32
	}
	return match target_arch {
		'' { host() }
		w.c_arch_arm32, w.c_arch_i386 { ilp32 }
		else { host_64 }
	}
}

// prim_size returns the native byte size of primitive kind `t` for this `DataLayout`.
// Untyped kinds resolve to their default typed kind (e.g. `untyped_int` -> `int`).
pub fn (dl DataLayout) prim_size(t w.Type) int {
	return match t {
		.i8, .u8, .bool, .char, .untyped_bool { 1 }
		.i16, .u16 { 2 }
		.i32, .int, .u32, .f32, .untyped_int, .untyped_rune { 4 }
		.i64, .u64, .f64 { 8 }
		.isize, .usize { int(dl.pointer_size) }
		.untyped_float { 8 }
		else { panic('(${@FILE_LINE}) unexpected "${t}" in prim_size') }
	}
}

// size_of returns the native (C-ABI) byte size of type `t` for this `DataLayout`.
// A reference (`&T`, `&&T`, ...) is always one pointer.
pub fn (dl DataLayout) size_of(t types.Type) int {
	if t.is_ref() {
		return int(dl.pointer_size)
	}
	base := t.unwrap_alias()
	if base.is_ref() {
		return int(dl.pointer_size)
	}
	return match base {
		types.Primitive {
			dl.prim_size(base.type)
		}
		types.Rune {
			4
		}
		types.Enum {
			dl.prim_size(base.as_type)
		}
		types.String {
			// `struct string { str &u8; len u32 }`
			dl.struct_size([types.Type(types.Primitive{ type: .u8, refs: 1 }),
				types.Type(types.Primitive{
					type: .u32
				})])
		}
		types.FixedArray {
			if base.len <= 0 {
				0
			} else {
				stride := round_up(dl.size_of(base.value_type), dl.align_of(base.value_type))
				stride * base.len
			}
		}
		types.Struct {
			if cl := dl.c_layout(base) {
				cl.size
			} else {
				dl.struct_size(base.fields.map(it.type))
			}
		}
		types.Union {
			if cl := dl.c_layout(base) {
				cl.size
			} else {
				mut max := 0
				for f in base.fields {
					s := dl.size_of(f.type)
					if s > max {
						max = s
					}
				}
				round_up(max, dl.align_of(base))
			}
		}
		types.Array {
			dl.builtin_size(dl.array_size, w.c_builtin_array_ident)
		}
		types.Map {
			dl.builtin_size(dl.map_size, w.c_builtin_map_ident)
		}
		types.Deferred, types.TRef {
			panic('(${@FILE_LINE}) size_of of unresolved type "${base.debug()}" it should have been resolved before hitting this notice')
		}
		else {
			// FnType, Void, Nil, Err
			int(dl.pointer_size)
		}
	}
}

// align_of returns the native alignment requirement of type `t` for this `DataLayout`.
pub fn (dl DataLayout) align_of(t types.Type) int {
	if t.is_ref() {
		return int(dl.pointer_align)
	}
	base := t.unwrap_alias()
	if base.is_ref() {
		return int(dl.pointer_align)
	}
	return match base {
		types.Primitive {
			a := dl.prim_size(base.type)
			if a < 1 {
				1
			} else {
				a
			}
		}
		types.Rune {
			4
		}
		types.Enum {
			dl.prim_size(base.as_type)
		}
		types.String {
			int(dl.pointer_align)
		}
		types.FixedArray {
			dl.align_of(base.value_type)
		}
		types.Struct, types.Union {
			if cl := dl.c_layout(base) {
				if cl.align > 0 {
					cl.align
				} else {
					dl.fields_align(base.fields)
				}
			} else {
				dl.fields_align(base.fields)
			}
		}
		types.Array {
			dl.builtin_size(dl.array_align, w.c_builtin_array_ident)
		}
		types.Map {
			dl.builtin_size(dl.map_align, w.c_builtin_map_ident)
		}
		types.Deferred, types.TRef {
			panic('(${@FILE_LINE}) align_of of unresolved type "${base.debug()}" should have been resolved at this point')
		}
		else {
			int(dl.pointer_align)
		}
	}
}

// fields_align returns the most strict alignment of `fields`.
fn (dl DataLayout) fields_align(fields []types.Field) int {
	mut max := 1
	for f in fields {
		a := dl.align_of(f.type)
		if a > max {
			max = a
		}
	}
	return max
}

// builtin_size returns `size`, or panics if the builtin `array`/`map` type layout is missing.
fn (dl DataLayout) builtin_size(size int, ident string) int {
	if size <= 0 {
		panic('(${@FILE_LINE}) DataLayout has no builtin `${ident}` type layout, use `Facts.data_layout()`')
	}
	return size
}

pub fn (dl DataLayout) field_offsets(fields []types.Type) []int {
	mut offsets := []int{cap: fields.len}
	mut offset := 0
	for ft in fields {
		a := dl.align_of(ft)
		offset = round_up(offset, a)
		offsets << offset
		offset += dl.size_of(ft)
	}
	return offsets
}

// struct_size returns the native size of a struct made of `fields`, including padding.
pub fn (dl DataLayout) struct_size(fields []types.Type) int {
	mut offset := 0
	mut max_align := 1
	for ft in fields {
		a := dl.align_of(ft)
		if a > max_align {
			max_align = a
		}
		offset = round_up(offset, a)
		offset += dl.size_of(ft)
	}
	return round_up(offset, max_align)
}

// round_up rounds `n` up to the nearest multiple of `align` (`align` must be >= 1).
fn round_up(n int, align int) int {
	if align <= 1 {
		return n
	}
	return (n + align - 1) / align * align
}
