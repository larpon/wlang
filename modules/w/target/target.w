// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w
$import w.types

// DataLayout describes the ABI (native sizes/alignment/offsets) of a compilation target.
// NOTE: it does NOT describe the bytecode VM's `Value` representation
pub struct DataLayout {
	pointer_size  u8 = 8
	pointer_align u8 = 8
	int64_align   u8 = 8 // alignment of `i64`, `u64` and `f64` in structs
	// Layout of builtin `array`/`map` types. `0` means "not set yet".
	array_size    int
	array_align   int
	map_size      int
	map_align     int
	foreign       #[string]CLayout // Layout declared by `@[foreign: <lib>; size: <bytes>]`, key: `<scope_id>.<ident>`
}

// CLayout is the C-ABI layout of a `@[foreign]` type declared via `@[foreign: <lib>; size: <bytes>; align: <bytes>]`.
// NOTE: `align` is `0` it was NOT declared
pub struct CLayout {
	size  int
	align int
}

// c_layout returns the declared layout of a `@[foreign]` type `tid`, or `none`.
pub fn (d &DataLayout) c_layout(ts &types.Types, tid types.TypeId) ?CLayout {
	if d.foreign.len == 0 {
		return none
	}
	rec := ts.get(tid)
	if rec.kind != .struct_type && rec.kind != .union_type {
		return none
	}
	key :: '${rec.data.st.scope_id}.${rec.data.st.ident}' // scratch
	if key in d.foreign {
		out :: d.foreign[key]
		context.@allocator.free(key.str)
		return out
	}
	context.@allocator.free(key.str)
	return none
}

// register_foreign records the declared C layout of a `@[foreign]` type under `key`
// (`<scope_id>.<ident>`, see `register_c_layout`).
pub fn (d &DataLayout) register_foreign(key string, l CLayout) {
	d.foreign[key] = l
}

// foreign_layout returns the declared C layout registered under `key`, or `none`.
pub fn (d &DataLayout) foreign_layout(key string) ?CLayout {
	if d.foreign.len == 0 {
		return none
	}
	if key in d.foreign {
		return d.foreign[key]
	}
	return none
}

// set_builtin_types sets the layout of the builtin `array`/`map` types.
pub fn (d &DataLayout) set_builtin_types(ts &types.Types, array_rec types.TypeId, map_rec types.TypeId) {
	d.array_size = d.size_of(ts, array_rec)
	d.array_align = d.align_of(ts, array_rec)
	d.map_size = d.size_of(ts, map_rec)
	d.map_align = d.align_of(ts, map_rec)
}

// host_64 is the default for a 64-bit host (LP64-ish: pointer/isize/usize/i64 = 8 bytes, `int`/`i32` = 4, natural alignment).
// It matches, or should match the V/C layout `cmd/wlang` is built against.
// Others are:
// - ILP32 (32-bit Unix/Windows?)
// - LP64  (64-bit Unix/macOS) <- host_64 is this
// - LLP64 (64-bit Windows)
pub fn host_64() DataLayout {
	return DataLayout{}
}

// ilp32 returns the layout of a 32-bit target (pointer/isize/usize = 4 bytes, `i64`/`f64` = 8, natural alignment).
pub fn ilp32() DataLayout {
	return DataLayout{
		pointer_size:  4
		pointer_align: 4
	}
}

// i386_sysv returns the layout of the i386 System V ABI, `ilp32` with 8-byte scalars aligned to 4 in structs.
pub fn i386_sysv() DataLayout {
	return DataLayout{
		pointer_size:  4
		pointer_align: 4
		int64_align:   4
	}
}

// arches are the `-arch` target architectures.
pub arches :: [4]string{
	w.c_arch_amd64,
	w.c_arch_arm64,
	w.c_arch_arm32,
	w.c_arch_i386,
}

// host_arch returns the `-arch` name of the architecture this compiler runs on, or `''` if unknown.
pub fn host_arch() string {
	$if @arch.amd64 {
		return w.c_arch_amd64
	} $else $if @arch.arm64 {
		return w.c_arch_arm64
	} $else $if @arch.arm32 {
		return w.c_arch_arm32
	} $else $if @arch.i386 {
		return w.c_arch_i386
	}
	return ''
}

// host returns the data layout of the host this compiler runs on.
pub fn host() DataLayout {
	$if @arch.i386 && !@os.windows {
		return i386_sysv()
	}
	$if @arch.arm32 || @arch.i386 || @arch.wasm32 {
		return ilp32()
	}
	return host_64()
}

// for_target returns the data layout of the `-os`/`-arch` target, empty values are the host's.
pub fn for_target(target_os string, target_arch string) DataLayout {
	if target_os == w.c_os_wasm32_emcc || target_os == w.c_os_wasi {
		return ilp32()
	}
	if target_arch == '' {
		return host()
	}
	if target_arch == w.c_arch_i386 && target_os != w.c_os_windows {
		return i386_sysv()
	}
	if target_arch == w.c_arch_arm32 || target_arch == w.c_arch_i386 {
		return ilp32()
	}
	return host_64()
}

// prim_size returns the native byte size of primitive kind `t` for this `DataLayout`.
// Untyped kinds resolve to their default typed kind (e.g. `untyped_int` -> `int`).
pub fn (d &DataLayout) prim_size(t types.Prim) int {
	return match t {
		.i8, .u8, .bool, .char, .untyped_bool { 1 }
		.i16, .u16 { 2 }
		.i32, .int, .u32, .f32, .untyped_int, .untyped_rune { 4 }
		.i64, .u64, .f64 { 8 }
		.isize, .usize { int(d.pointer_size) }
		.untyped_float { 8 }
		else { panic('(${@code.file}:${@code.line}) unexpected "${t}" in prim_size') }
	}
}

// size_of returns the native (C-ABI) byte size of type `tid` for this `DataLayout`.
// A reference (`&T`, `&&T`, ...) is always one pointer.
pub fn (d &DataLayout) size_of(ts &types.Types, tid types.TypeId) int {
	if ts.is_ref(tid) {
		return int(d.pointer_size)
	}
	base := ts.unwrap_alias(tid)
	if ts.is_ref(base) {
		return int(d.pointer_size)
	}
	rec :: ts.get(base)
	match rec.kind {
		.primitive {
			return d.prim_size(rec.data.prim.prim)
		}
		.rune_type {
			return 4
		}
		.enum_type {
			return d.prim_size(rec.data.en.as_prim)
		}
		.string_type {
			// `struct string { str &u8; len u32 }`
			return round_up(int(d.pointer_size) + 4, int(d.pointer_align))
		}
		.fixed_array {
			if rec.data.fa.len <= 0 {
				return 0
			}
			stride :: round_up(d.size_of(ts, rec.data.fa.value_type), d.align_of(ts, rec.data.fa.value_type))
			return stride * rec.data.fa.len
		}
		.struct_type {
			if cl := d.c_layout(ts, base) {
				return cl.size
			}
			return d.struct_size(ts, rec.data.st.fields)
		}
		.union_type {
			if cl := d.c_layout(ts, base) {
				return cl.size
			}
			max := 0
			for f in rec.data.st.fields {
				s :: d.size_of(ts, f.tid)
				if s > max {
					max = s
				}
			}
			return round_up(max, d.align_of(ts, base))
		}
		.array {
			return d.builtin_size(d.array_size, w.c_builtin_array_ident)
		}
		.map_type {
			return d.builtin_size(d.map_size, w.c_builtin_map_ident)
		}
		.deferred, .tref {
			panic('(${@code.file}:${@code.line}) size_of of unresolved type "${ts.ident(base)}" it should have been resolved before hitting this notice')
		}
		else {
			// FnType, Void, Nil, Err
			return int(d.pointer_size)
		}
	}
	return int(d.pointer_size)
}

// prim_align returns native alignment of primitive kind `t` in structs for this `DataLayout`.
pub fn (d &DataLayout) prim_align(t types.Prim) int {
	size :: d.prim_size(t)
	if size < 1 {
		return 1
	}
	if size == 8 {
		return int(d.int64_align)
	}
	return size
}

// align_of returns native alignment requirement of type `tid` for this `DataLayout`.
pub fn (d &DataLayout) align_of(ts &types.Types, tid types.TypeId) int {
	if ts.is_ref(tid) {
		return int(d.pointer_align)
	}
	base := ts.unwrap_alias(tid)
	if ts.is_ref(base) {
		return int(d.pointer_align)
	}
	rec :: ts.get(base)
	match rec.kind {
		.primitive {
			return d.prim_align(rec.data.prim.prim)
		}
		.rune_type {
			return 4
		}
		.enum_type {
			return d.prim_align(rec.data.en.as_prim)
		}
		.string_type {
			return int(d.pointer_align)
		}
		.fixed_array {
			return d.align_of(ts, rec.data.fa.value_type)
		}
		.struct_type, .union_type {
			if cl := d.c_layout(ts, base) {
				if cl.align > 0 {
					return cl.align
				}
				return d.fields_align(ts, rec.data.st.fields)
			}
			return d.fields_align(ts, rec.data.st.fields)
		}
		.array {
			return d.builtin_size(d.array_align, w.c_builtin_array_ident)
		}
		.map_type {
			return d.builtin_size(d.map_align, w.c_builtin_map_ident)
		}
		.deferred, .tref {
			panic('(${@code.file}:${@code.line}) align_of of unresolved type "${ts.ident(base)}" should have been resolved at this point')
		}
		else {
			return int(d.pointer_align)
		}
	}
	return int(d.pointer_align)
}

// fields_align returns the most strict alignment of `fields`.
fn (d &DataLayout) fields_align(ts &types.Types, fields []types.TypeField) int {
	max := 1
	for f in fields {
		a :: d.align_of(ts, f.tid)
		if a > max {
			max = a
		}
	}
	return max
}

// builtin_size returns `size`, or panics if the builtin `array`/`map` type layout is missing.
fn (d &DataLayout) builtin_size(size int, ident string) int {
	if size <= 0 {
		panic('(${@code.file}:${@code.line}) DataLayout has no builtin `${ident}` type layout, use `set_builtin_types`')
	}
	return size
}

// field_offsets returns the C-ABI byte offset of each of `fields`.
pub fn (d &DataLayout) field_offsets(ts &types.Types, fields []types.TypeField, allocator mem.Allocator) []int {
	offsets := []int{cap: fields.len, @allocator: allocator}
	offset := 0
	for f in fields {
		a := d.align_of(ts, f.tid)
		offset = round_up(offset, a)
		offsets << offset
		offset += d.size_of(ts, f.tid)
	}
	return offsets
}

// struct_size returns the native size of a struct made of `fields`, including padding.
pub fn (d &DataLayout) struct_size(ts &types.Types, fields []types.TypeField) int {
	offset := 0
	max_align := 1
	for f in fields {
		a := d.align_of(ts, f.tid)
		if a > max_align {
			max_align = a
		}
		offset = round_up(offset, a)
		offset += d.size_of(ts, f.tid)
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
