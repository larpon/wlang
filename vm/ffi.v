// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module vm

import ffi
import dl
import dl.loader
import os
import w
import w.types
import w.bytecode as bc

fn C.gettid() int

// Load a library from a list of paths
const default_libc_paths = [
	$d('ffi_libc_path', '/usr/lib/libc.so.6'),
	'${@VMODROOT}/libc.so',
	// 'C:\\Windows\\System32\\shell32.dll',
	// 'shell32',
]

const default_libm_paths = [
	$d('ffi_libm_path', '/usr/lib/libm.so'),
	'/usr/lib/libm.so.6',
	'${@VMODROOT}/libm.so',
]

// Windows C runtime
const default_msvcrt_paths = [
	$d('ffi_msvcrt_path', 'C:\\Windows\\System32\\msvcrt.dll'),
	'msvcrt.dll',
	'msvcrt',
]

const supported_system_libs = ['libc', 'libm', 'msvcrt']

fn get_default_paths_from_lib_name(lib string) []string {
	return match lib {
		'libc' {
			default_libc_paths
		}
		'libm' {
			default_libm_paths
		}
		'msvcrt' {
			default_msvcrt_paths
		}
		else {
			panic('(${@FILE_LINE}) FFI dynamic system library "${lib}" has no default paths this should not happen')
		}
	}
}

// FFIStructTypeDesc holds a cached libffi aggregate type descriptor and its
// NULL-terminated elements array. Both must outlive any ffi.prep_cif / ffi.call
// that uses this type.
struct FFIStructTypeDesc {
	ffi_type &ffi.Type = unsafe { nil } // pointer into a heap-alloc'd C.ffi_type
	elements []voidptr // NULL-terminated array of field ffi_type pointers
mut:
	offsets []usize // libffi field offsets
}

// FFICallCtx holds per-call state that must survive ffi.prep_cif and ffi.call.
// Stack-allocated in call(); goes out of scope once the FFI call returns.
struct FFICallCtx {
	memory &Memory = unsafe { nil }
mut:
	ret_ffi_type    &ffi.Type = unsafe { nil } // return struct descriptor (set by rtype_for)
	ret_offsets     []usize       // cached libffi field offsets for the return-struct, if any
	struct_buffers  []voidptr     // marshaled C-layout data buffers
	args            []bc.Value    // original W arguments (for tracking allocation sizes)
	addr_of_entries []AddrOfEntry // VM addr_of writeback queue, used to identify true `&Prim` out-params
	// `&Prim`
	prim_out_bufs  [c_ffi_max_args]u64
	prim_out_ptrs  [c_ffi_max_args]bc.Pointer
	prim_out_kinds [c_ffi_max_args]w.Type
	prim_out_len   int
}

// c_ffi_max_args is the number of `&Prim` param slots per FFI call.
const c_ffi_max_args = 16

pub struct FFI {
mut:
	system_libs       map[string]FFIDynLib
	user_libs         map[string]FFIDynLib
	struct_type_cache map[string]FFIStructTypeDesc
	scratch_ff_types  [c_ffi_max_args]&ffi.Type
	scratch_val_store [c_ffi_max_args]u64
	scratch_ff_values [c_ffi_max_args]voidptr
	user_lib_resolver FFIUserLibResolver = unsafe { nil } // Resolve a dynamic library through this, if all else fails
}

pub struct FFIDynLib {
mut:
	loader &loader.DynamicLibLoader = unsafe { nil }
	// lib bc.FFILib
}

pub fn (mut f FFI) shutdown() ! {
	for _, mut ffi_dyn_lib in f.system_libs {
		ffi_dyn_lib.loader.unregister()
	}
	for _, mut ffi_dyn_lib in f.user_libs {
		ffi_dyn_lib.loader.unregister()
	}
}

pub fn (mut f FFI) ensure_access(ffi_sym bc.FFISymbol) ! {
	ffi_lib := ffi_sym.foreign.type as types.FFILib
	return f.ensure_lib_access(ffi_lib)
}

fn (mut f FFI) ensure_lib_access(ffi_lib types.FFILib) ! {
	lib := ffi_lib.lib
	if lib in f.system_libs {
		return
	}
	if lib in f.user_libs {
		return
	}
	mut dyn_lib := FFIDynLib{}
	if ffi_lib.type == .system {
		if lib !in supported_system_libs {
			return error('(${@FILE_LINE}) FFI dynamic system library "${lib}" is not supported')
		}
		// NOTE: each VM owns a private DynamicLibLoader rather than going through
		// `loader.get_or_create_dynamic_lib_loader`. The shared registry's
		// `handle`/`sym_map` are not thread-safe and races there were tripping
		// the nil-symbol panic when VMs ran on parallel worker threads.
		dyn_lib.loader = &loader.DynamicLibLoader{
			key:   lib // e.g. 'libc'
			paths: get_default_paths_from_lib_name(lib)
		}
		f.system_libs[lib] = dyn_lib
	} else {
		// .user: lib holds a relative path (e.g. './libSDL3.so'), resolved against cwd (project root)
		abs_path := os.abs_path(lib)
		dyn_lib.loader = &loader.DynamicLibLoader{
			key:   lib
			paths: [abs_path]
		}
		f.user_libs[lib] = dyn_lib
	}
}

fn (mut f FFI) resolve_sym(ffi_sym bc.FFISymbol) !voidptr {
	ffi_lib := ffi_sym.foreign.type as types.FFILib
	return f.resolve_lib_sym(ffi_lib, ffi_sym.foreign.symbol)
}

fn ffi_lib_debug_info(loader_key string, paths []string, sym_name string) string {
	mut lines := []string{}
	lines << 'lib key: "${loader_key}"  symbol: "${sym_name}"  pid: ${os.getpid()}'
	$if linux {
		lines << 'tid: ${C.gettid()}'
	}
	last_dl_err := dl.dlerror()
	if last_dl_err != '' {
		lines << 'dl.dlerror(): "${last_dl_err}"'
	} else {
		lines << 'dl.dlerror(): <empty>'
	}
	lines << 'configured paths (${paths.len}):'
	for p in paths {
		if !os.exists(p) {
			lines << '  - "${p}" (missing)'
			continue
		}
		size := os.file_size(p)
		real := os.real_path(p)
		lines << '  - "${p}" (size=${size}, real="${real}")'
	}
	$if linux {
		if content := os.read_file('/proc/self/maps') {
			mut matched := []string{}
			for line in content.split_into_lines() {
				if line.contains(loader_key) || line.contains('libc.so') || line.contains('libm.so') {
					matched << '  ${line}'
					if matched.len >= 12 {
						break
					}
				}
			}
			if matched.len > 0 {
				lines << '/proc/self/maps (filtered, max 12 lines):'
				lines << matched
			}
		}
	}
	return lines.join('\n')
}

fn (mut f FFI) open_user_lib_via_resolver(ffi_lib types.FFILib, sym_name string, original_paths []string, open_err string) ! {
	if isnil(f.user_lib_resolver) {
		return error('(${@FILE_LINE}) FFI loader could not load "${sym_name}" from ${ffi_lib.lib}: ${open_err}.
Usually this is because the library could not be found. The following list of locations was searched: ${original_paths}')
	}
	alt := f.user_lib_resolver(ffi_lib.lib) or {
		return error('(${@FILE_LINE}) FFI loader could not load "${sym_name}" from ${ffi_lib.lib}: ${open_err}.
The user-supplied resolver also failed: ${err.msg()}')
	}
	if alt == '' {
		return error('(${@FILE_LINE}) FFI loader could not load "${sym_name}" from ${ffi_lib.lib}: ${open_err}.
Usually this is because the library could not be found. The following list of locations was searched: ${original_paths}')
	}
	mut new_paths := original_paths.clone()
	new_paths << alt
	mut new_loader := &loader.DynamicLibLoader{
		key:   ffi_lib.lib
		paths: new_paths
	}
	new_loader.open() or {
		return error('(${@FILE_LINE}) FFI loader could not load "${sym_name}" from ${ffi_lib.lib}: ${err.msg()}.
Usually this is because the library could not be found. The following list of locations was searched: ${new_paths}')
	}
	f.user_libs[ffi_lib.lib] = FFIDynLib{
		loader: new_loader
	}
}

fn (mut f FFI) resolve_lib_sym(ffi_lib types.FFILib, sym_name string) !voidptr {
	mut ffi_dyn_lib := if ffi_lib.type == .system {
		f.system_libs[ffi_lib.lib] or {
			return error('(${@FILE_LINE}) FFI symbol "${sym_name}" not found in system dynamic libraries')
		}
	} else {
		f.user_libs[ffi_lib.lib] or {
			return error('(${@FILE_LINE}) FFI symbol "${sym_name}" not found in user dynamic libraries')
		}
	}
	mut dl_loader := ffi_dyn_lib.loader

	dl_loader.open() or {
		if ffi_lib.type != .user {
			return error('(${@FILE_LINE}) FFI loader could not load "${sym_name}" from ${dl_loader.key}: ${err.msg()}.
Usually this is because the library could not be found. The following list of locations was searched: ${dl_loader.paths}')
		}
		f.open_user_lib_via_resolver(ffi_lib, sym_name, dl_loader.paths, err.msg())!
		new_entry := f.user_libs[ffi_lib.lib] or {
			return error('(${@FILE_LINE}) FFI resolver: user lib "${ffi_lib.lib}" missing after retry')
		}
		dl_loader = new_entry.loader
	}
	ff_sym := dl_loader.get_sym(sym_name) or {
		diag := ffi_lib_debug_info(dl_loader.key, dl_loader.paths, sym_name)
		return error('(${@FILE_LINE}) FFI loader could not resolve symbol "${sym_name}" from ${dl_loader.key}: ${err.msg()}.
The library opened, but the symbol was not exported or could not be resolved.
--- DEBUG diagnostics ---
${diag}')
	}
	if isnil(ff_sym) {
		diag := ffi_lib_debug_info(dl_loader.key, dl_loader.paths, sym_name)
		panic('(${@FILE_LINE}) FFI loader returned a nil symbol for "${sym_name}" without any errors.
This should not happen. If you see this, either dl.loader has regressed or maybe the DynamicLibLoader is being shared across threads?
--- DEBUG diagnostics ---
${diag}')
	}
	return ff_sym
}

// primitive_c_size returns the C-ABI byte size for a W primitive kind, or
// `none`.
// TODO: implement and use Primitive type's `size` field instead.
fn primitive_c_size(prim w.Type) ?int {
	return match prim {
		.i8, .u8, .bool, .char { 1 }
		.i16, .u16 { 2 }
		.i32, .int, .u32, .f32 { 4 }
		.i64, .u64, .isize, .usize, .f64 { 8 }
		else { none }
	}
}

fn write_primitive_to_c_buf(buf voidptr, prim w.Type, val bc.Value) {
	unsafe {
		match prim {
			.f32 {
				*(&f32(buf)) = f32(bc.numeric_to_f64(val))
			}
			.f64 {
				*(&f64(buf)) = bc.numeric_to_f64(val)
			}
			.i8 {
				*(&i8(buf)) = i8(bc.numeric_to_i64(val))
			}
			.u8, .char {
				*(&u8(buf)) = u8(bc.numeric_to_u64(val))
			}
			.i16 {
				*(&i16(buf)) = i16(bc.numeric_to_i64(val))
			}
			.u16 {
				*(&u16(buf)) = u16(bc.numeric_to_u64(val))
			}
			.int, .i32 {
				*(&i32(buf)) = i32(bc.numeric_to_i64(val))
			}
			.u32 {
				*(&u32(buf)) = u32(bc.numeric_to_u64(val))
			}
			.i64, .isize {
				*(&i64(buf)) = bc.numeric_to_i64(val)
			}
			.u64, .usize {
				*(&u64(buf)) = bc.numeric_to_u64(val)
			}
			.bool {
				b := if val.type == .bool { val.as_bool() } else { false }
				*(&u8(buf)) = if b { u8(1) } else { u8(0) }
			}
			else {}
		}
	}
}

fn read_primitive_from_c_buf(m &Memory, buf voidptr, prim w.Type) bc.Value {
	return unsafe {
		match prim {
			.f32 { m.make_value(*(&f32(buf))) }
			.f64 { m.make_value(*(&f64(buf))) }
			.int, .i32 { m.make_value(int(*(&i32(buf)))) }
			.u32 { m.make_value(*(&u32(buf))) }
			.i64 { m.make_value(*(&i64(buf))) }
			.isize { m.make_value(isize(*(&i64(buf)))) }
			.u64 { m.make_value(*(&u64(buf))) }
			.usize { m.make_value(usize(*(&u64(buf)))) }
			.bool { m.make_value(*(&u8(buf)) != 0) }
			.u8, .char { m.make_value(*(&u8(buf))) }
			.i8 { m.make_value(*(&i8(buf))) }
			.u16 { m.make_value(*(&u16(buf))) }
			.i16 { m.make_value(*(&i16(buf))) }
			else { bc.c_nil_value }
		}
	}
}

// primitive_ffi_type_ref returns the libffi Type pointer for a W primitive.
fn primitive_ffi_type_ref(prim types.Primitive) !&ffi.Type {
	return match prim.type {
		.f32 {
			ffi.type_f32_ref
		}
		.f64 {
			ffi.type_f64_ref
		}
		.int, .i32 {
			ffi.type_i32_ref
		}
		.u32 {
			ffi.type_u32_ref
		}
		.bool, .u8 {
			ffi.type_u8_ref
		}
		.u64, .usize {
			ffi.type_u64_ref
		}
		.i8 {
			ffi.type_i8_ref
		}
		.u16 {
			ffi.type_u16_ref
		}
		.i16 {
			ffi.type_i16_ref
		}
		.i64 {
			ffi.type_i64_ref
		}
		.char {
			ffi.type_u8_ref
		}
		else {
			error('(${@FILE_LINE}) primitive type "${prim.type}" has no libffi type ref')
		}
	}
}

fn field_primitive_type(t types.Type) ?w.Type {
	return match t {
		types.Primitive {
			t.type
		}
		types.Enum {
			t.as_type
		}
		else {
			none
		}
	}
}

// get_cached_or_make_struct_ffi_type builds (or retrieves from cache) the libffi `Type` for a W struct.
// TODO: nested struct fields are not yet supported.
fn (mut f FFI) get_cached_or_make_struct_ffi_type(struct_type types.Struct) !&ffi.Type {
	if cached := f.struct_type_cache[struct_type.ident] {
		return cached.ffi_type
	}

	// Build a NULL-terminated elements array (one pointer per field + terminator).
	mut elements := []voidptr{len: struct_type.fields.len + 1, init: unsafe { nil }}
	for i, field in struct_type.fields {
		prim := field_primitive_type(field.type) or {
			panic('TODO: (${@FILE_LINE}) FFI struct "${struct_type.ident}" field "${field.ident}": only primitive and enum fields are supported')
		}
		elements[i] = voidptr(primitive_ffi_type_ref(types.Primitive{ type: prim })!)
	}
	elements[struct_type.fields.len] = unsafe { nil }

	ffi_t := ffi.make_struct_type(elements.data)

	mut offsets := []usize{len: struct_type.fields.len}
	status := ffi.get_struct_offsets(ffi.c_default_abi, unsafe { &ffi.Type(voidptr(ffi_t)) },
		offsets.data)
	if status != .ok {
		return error('(${@FILE_LINE}) ffi.get_struct_offsets for "${struct_type.ident}" returned ${status}')
	}

	f.struct_type_cache[struct_type.ident] = FFIStructTypeDesc{
		ffi_type: unsafe { &ffi.Type(voidptr(ffi_t)) }
		elements: elements
		offsets:  offsets
	}

	return unsafe { f.struct_type_cache[struct_type.ident].ffi_type }
}

// marshal_struct converts a W Struct value into a newly allocated C-ABI buffer.
// NOTE: The caller must keep the returned pointer alive through the ffi.call.
fn marshal_struct(m &Memory, s bc.Struct, struct_type types.Struct, ffi_t &ffi.Type, offsets []usize) !voidptr {
	buf := unsafe { vcalloc(int(ffi.type_size(ffi_t))) }
	for i, field in struct_type.fields {
		prim := field_primitive_type(field.type) or {
			panic('(${@FILE_LINE}) unsupported field type in FFI struct "${struct_type.ident}.${field.ident}"')
		}
		primitive_c_size(prim) or {
			panic('(${@FILE_LINE}) unsupported field type "${prim}" in FFI struct "${struct_type.ident}.${field.ident}"')
		}
		w_val := s.get_field(field.ident) or { bc.c_nil_value }

		field_val := match w_val.type {
			.enum {
				m.make_value(w_val.as_enum().value)
			}
			else {
				w_val
			}
		}
		ptr := unsafe { voidptr(usize(buf) + offsets[i]) }
		write_primitive_to_c_buf(ptr, prim, field_val)
	}
	return buf
}

// unmarshal_struct reads a C-ABI buffer and returns a W Struct value.
fn unmarshal_struct(m &Memory, buf voidptr, struct_type types.Struct, ffi_t &ffi.Type, offsets []usize) !bc.Value {
	mut s := bc.Struct{
		ident: struct_type.ident
	}
	for i, field in struct_type.fields {
		prim := field_primitive_type(field.type) or {
			panic('(${@FILE_LINE}) unsupported field type in FFI struct "${struct_type.ident}.${field.ident}"')
		}
		primitive_c_size(prim) or {
			panic('(${@FILE_LINE}) unsupported field type "${prim}" in FFI struct "${struct_type.ident}.${field.ident}"')
		}
		ptr := unsafe { voidptr(usize(buf) + offsets[i]) }
		raw := read_primitive_from_c_buf(m, ptr, prim)
		field_val := if field.type is types.Enum {
			iv := bc.numeric_to_i64(raw)
			mut fi := ''
			for ef in field.type.fields {
				if ef.value == iv {
					fi = ef.ident
					break
				}
			}
			m.make_value(bc.Enum{
				ident:       field.type.ident
				field_ident: fi
				value:       iv
			})
		} else {
			raw
		}
		s.set_field(field.ident, field_val)
	}
	return m.make_value(s)
}

fn (mut f FFI) rtype_for(ffi_fn bc.FFISymbol, mut ctx FFICallCtx) !&ffi.Type {
	fn_type := ffi_fn.fn_type()
	fn_rt_type := fn_type.return_type or { return ffi.type_void_ref }

	if fn_rt_type.is_ref() {
		return ffi.type_pointer_ref
	}
	if fn_rt_type is types.Struct {
		st := fn_rt_type as types.Struct
		ffi_t := f.get_cached_or_make_struct_ffi_type(st)!
		ctx.ret_ffi_type = ffi_t
		if cached := f.struct_type_cache[st.ident] {
			ctx.ret_offsets = cached.offsets
		}
		return ffi_t
	}
	fn_rt := fn_rt_type as types.Primitive
	return primitive_ffi_type_ref(fn_rt)!
}

fn invoke(ffi_fn bc.FFISymbol, cif &ffi.Cif, ff_sym voidptr, ff_values_ptr voidptr, mut ctx FFICallCtx) !bc.Value {
	fn_type := ffi_fn.fn_type()
	fn_rt_type := fn_type.return_type or {
		ffi.call(cif, ff_sym, unsafe { nil }, ff_values_ptr)
		return bc.c_nil_value
	}

	if fn_rt_type.is_ref() {
		mut result := unsafe { nil }
		ffi.call(cif, ff_sym, &result, ff_values_ptr)
		return ctx.memory.make_value(bc.Pointer.make(u64(result)))
	}
	if fn_rt_type is types.Struct {
		ffi_t := ctx.ret_ffi_type
		if isnil(ffi_t) {
			panic('(${@FILE_LINE}) FFI function "${ffi_fn.name}": struct return type descriptor not set in ctx - this is a bug')
		}
		st := fn_rt_type as types.Struct
		offsets := ctx.ret_offsets
		buf := unsafe { vcalloc(int(ffi.type_size(ffi_t))) }
		ffi.call(cif, ff_sym, buf, ff_values_ptr)
		res := unmarshal_struct(ctx.memory, buf, st, ffi_t, offsets)!
		unsafe { free(buf) }
		return res
	}
	fn_rt := fn_rt_type as types.Primitive
	return match fn_rt.type {
		.f32 {
			mut result := f32(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			ctx.memory.make_value(result)
		}
		.f64 {
			mut result := f64(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			ctx.memory.make_value(result)
		}
		.i8 {
			mut result := i8(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			ctx.memory.make_value(result)
		}
		.u8 {
			mut result := u8(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			ctx.memory.make_value(result)
		}
		.int, .i32 {
			mut result := int(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			ctx.memory.make_value(result)
		}
		.u32 {
			mut result := u32(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			ctx.memory.make_value(result)
		}
		.i16 {
			mut result := i16(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			ctx.memory.make_value(result)
		}
		.u16 {
			mut result := u16(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			ctx.memory.make_value(result)
		}
		.i64 {
			mut result := i64(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			ctx.memory.make_value(result)
		}
		.u64 {
			mut result := u64(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			ctx.memory.make_value(result)
		}
		.isize {
			mut result := i64(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			ctx.memory.make_value(isize(result))
		}
		.usize {
			mut result := u64(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			ctx.memory.make_value(usize(result))
		}
		.char {
			mut result := u8(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			ctx.memory.make_value(result)
		}
		.bool {
			mut result := u8(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			ctx.memory.make_value(result != 0)
		}
		else {
			error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" return type "${fn_rt}" not implemented (or supported)')
		}
	}
}

// f64_to_bits "bit-cast" f64 to u64.
fn f64_to_bits(v f64) u64 {
	return unsafe { *(&u64(voidptr(&v))) }
}

// f32_to_bits "bit-casts" f32 to the lower 32 bits of u64 for libffi (little-endian safe?).
fn f32_to_bits(v f32) u64 {
	return unsafe { u64(*(&u32(voidptr(&v)))) }
}

fn try_setup_prim_out_param_raw(mut ctx FFICallCtx, inner types.Type, arg bc.Value, offset int, ff_types &&ffi.Type, val_store &u64) bool {
	if inner !is types.Primitive || arg.type != .pointer {
		return false
	}
	prim := (inner as types.Primitive).type
	primitive_c_size(prim) or { return false }
	ptr_val := arg.as_pointer()
	if !ctx.addr_of_entries.any(u64(it.ptr) == ptr_val.addr) {
		return false
	}
	if ctx.prim_out_len >= c_ffi_max_args {
		return false
	}
	slot := ctx.prim_out_len
	buf := unsafe { voidptr(&ctx.prim_out_bufs[slot]) }
	write_primitive_to_c_buf(buf, prim, dereference_pointer(ptr_val))
	ctx.prim_out_ptrs[slot] = ptr_val
	ctx.prim_out_kinds[slot] = prim
	ctx.prim_out_len = slot + 1
	unsafe {
		ff_types[offset] = ffi.type_pointer_ref
		val_store[offset] = u64(buf)
	}
	return true
}

fn (mut f FFI) gen_ffi_arg_raw(ffi_fn bc.FFISymbol, args []bc.Value, offset int, ff_types &&ffi.Type, val_store &u64, ff_values &voidptr, mut ctx FFICallCtx) ! {
	fn_type := ffi_fn.fn_type()
	param := fn_type.params[offset]
	arg := args[offset]

	if param.type.is_ref() {
		if arg.type == .struct {
			if param.type !is types.Struct {
				return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" arg "${param.ident}": W Struct passed for pointer type "${param.type.ident()}" - expected pointer-to-struct declaration')
			}
			struct_type := param.type as types.Struct
			ffi_t := f.get_cached_or_make_struct_ffi_type(struct_type)!
			cached := f.struct_type_cache[struct_type.ident] or {
				return error('(${@FILE_LINE}) FFI struct cache miss for "${struct_type.ident}"')
			}
			buf := marshal_struct(ctx.memory, arg.as_struct(), struct_type, ffi_t, cached.offsets)!
			ctx.struct_buffers << buf
			unsafe {
				ff_types[offset] = ffi.type_pointer_ref
				val_store[offset] = u64(buf)
			}
			return
		}
		if try_setup_prim_out_param_raw(mut ctx, param.type, arg, offset, ff_types, val_store) {
			return
		}
		unsafe {
			ff_types[offset] = ffi.type_pointer_ref
			val_store[offset] = if arg.type == .nil {
				u64(0)
			} else {
				arg.as_pointer().addr
			}
		}
		return
	}

	if param.type is types.Struct {
		if arg.type != .struct {
			return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" arg "${param.ident}": expected a W Struct value for struct-by-value parameter')
		}
		struct_type := param.type as types.Struct
		ffi_t := f.get_cached_or_make_struct_ffi_type(struct_type)!
		cached := f.struct_type_cache[struct_type.ident] or {
			return error('(${@FILE_LINE}) FFI struct cache miss for "${struct_type.ident}"')
		}
		buf := marshal_struct(ctx.memory, arg.as_struct(), struct_type, ffi_t, cached.offsets)!
		ctx.struct_buffers << buf
		unsafe {
			ff_types[offset] = ffi_t
			ff_values[offset] = buf
		}
		return
	}

	arg_t := param.type as types.Primitive
	unsafe {
		match arg_t.type {
			.f32 {
				val_store[offset] = f32_to_bits(f32(bc.numeric_to_f64(arg)))
				ff_types[offset] = ffi.type_f32_ref
			}
			.f64 {
				val_store[offset] = f64_to_bits(bc.numeric_to_f64(arg))
				ff_types[offset] = ffi.type_f64_ref
			}
			.i8 {
				val_store[offset] = u64(i8(bc.numeric_to_i64(arg)))
				ff_types[offset] = ffi.type_i8_ref
			}
			.u8 {
				val_store[offset] = u64(u8(bc.numeric_to_u64(arg)))
				ff_types[offset] = ffi.type_u8_ref
			}
			.i16 {
				val_store[offset] = u64(i16(bc.numeric_to_i64(arg)))
				ff_types[offset] = ffi.type_i16_ref
			}
			.u16 {
				val_store[offset] = u64(u16(bc.numeric_to_u64(arg)))
				ff_types[offset] = ffi.type_u16_ref
			}
			.int, .i32 {
				val_store[offset] = u64(i32(bc.numeric_to_i64(arg)))
				ff_types[offset] = ffi.type_i32_ref
			}
			.u32 {
				val_store[offset] = u64(u32(bc.numeric_to_u64(arg)))
				ff_types[offset] = ffi.type_u32_ref
			}
			.isize, .i64 {
				val_store[offset] = u64(bc.numeric_to_i64(arg))
				ff_types[offset] = ffi.type_i64_ref
			}
			.usize, .u64 {
				val_store[offset] = bc.numeric_to_u64(arg)
				ff_types[offset] = ffi.type_u64_ref
			}
			else {
				return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" argument "${param.ident}" type "${arg_t.ident()}" not implemented (or supported)')
			}
		}
	}
}

fn unsupported_ffi_var_type(ffi_sym bc.FFISymbol) IError {
	return error('(${@FILE_LINE}) FFI variable "${ffi_sym.name}": only pointer and primitive types are supported, got "${ffi_sym.type.ident()}"')
}

// NOTE: never cache the returned pointer for thread-local accessors it differs per thread.
// TODO: should there be W syntax to mark them?
fn (mut f FFI) resolve_getter_addr(ffi_sym bc.FFISymbol) !voidptr {
	ff_sym := f.resolve_sym(ffi_sym)!
	mut cif := ffi.Cif{}
	prep := ffi.prep_cif(&cif, ffi.c_default_abi, 0, ffi.type_pointer_ref, unsafe { nil })
	if prep != .ok {
		return error('(${@FILE_LINE}) FFI getter "${ffi_sym.name}" (\$foreign ${(ffi_sym.foreign.type as types.FFILib).lib} fn \'${ffi_sym.foreign.symbol}\'): prep_cif returned ${prep}')
	}
	mut result := voidptr(unsafe { nil })
	ffi.call(&cif, ff_sym, &result, unsafe { nil })
	if isnil(result) {
		return error('(${@FILE_LINE}) FFI getter "${ffi_sym.name}" returned a nil pointer')
	}
	return result
}

pub fn (mut f FFI) read_var(m &Memory, ffi_sym bc.FFISymbol) !bc.Value {
	if ffi_sym.foreign.is_getter {
		addr := f.resolve_getter_addr(ffi_sym)!
		if ffi_sym.type is types.Primitive {
			return read_primitive_from_c_buf(m, addr, (ffi_sym.type as types.Primitive).type)
		}
		return error('(${@FILE_LINE}) FFI getter variable "${ffi_sym.name}": only primitive value types are supported, got "${ffi_sym.type.ident()}"')
	}
	addr := f.resolve_sym(ffi_sym)!
	if ffi_sym.type.is_ref() {
		return m.make_value(bc.Pointer.make(unsafe { *(&u64(addr)) }))
	}
	if ffi_sym.type is types.Primitive {
		return read_primitive_from_c_buf(m, addr, (ffi_sym.type as types.Primitive).type)
	}
	return unsupported_ffi_var_type(ffi_sym)
}

pub fn (mut f FFI) write_var(ffi_sym bc.FFISymbol, val bc.Value) ! {
	if ffi_sym.foreign.is_getter {
		addr := f.resolve_getter_addr(ffi_sym)!
		if ffi_sym.type is types.Primitive {
			write_primitive_to_c_buf(addr, (ffi_sym.type as types.Primitive).type, val)
			return
		}
		return error('(${@FILE_LINE}) FFI getter variable "${ffi_sym.name}": only primitive value types are supported, got "${ffi_sym.type.ident()}"')
	}
	addr := f.resolve_sym(ffi_sym)!
	if ffi_sym.type.is_ref() {
		ptr_val := match val.type {
			.pointer { val.as_pointer().addr }
			.nil { u64(0) }
			else { return error('(${@FILE_LINE}) FFI variable "${ffi_sym.name}": expected pointer or nil for write, got ${val.type_name()}') }
		}
		unsafe {
			*(&u64(addr)) = ptr_val
		}
		return
	}
	if ffi_sym.type is types.Primitive {
		write_primitive_to_c_buf(addr, (ffi_sym.type as types.Primitive).type, val)
		return
	}
	return unsupported_ffi_var_type(ffi_sym)
}

pub fn (mut f FFI) call(memory &Memory, ffi_fn bc.FFISymbol, args []bc.Value, addr_of_entries []AddrOfEntry) !bc.Value {
	if intercepted := f.intercept_libc_mem(memory, ffi_fn, args) {
		return intercepted
	}
	ff_sym := f.resolve_sym(ffi_fn)!
	fn_type := ffi_fn.fn_type()
	ff_nargs := u32(fn_type.params.len)
	assert ff_nargs == args.len

	mut ctx := FFICallCtx{
		memory:          memory
		addr_of_entries: addr_of_entries
	}
	ff_rtype := f.rtype_for(ffi_fn, mut ctx)!

	if ff_nargs > u32(c_ffi_max_args) {
		return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" has ${ff_nargs} arguments which exceeds the compile-time max ${c_ffi_max_args}. Bump `c_ffi_max_args`.')
	}

	mut ff_types := unsafe { &f.scratch_ff_types[0] }
	mut val_store := unsafe { &f.scratch_val_store[0] }
	mut ff_values := unsafe { &f.scratch_ff_values[0] }
	for i in 0 .. int(ff_nargs) {
		unsafe {
			ff_types[i] = nil
			val_store[i] = 0
			ff_values[i] = nil
		}
	}
	for i in 0 .. int(ff_nargs) {
		f.gen_ffi_arg_raw(ffi_fn, args, i, ff_types, val_store, ff_values, mut ctx)!
	}

	for i in 0 .. int(ff_nargs) {
		unsafe {
			if isnil(ff_values[i]) {
				ff_values[i] = &val_store[i]
			}
		}
	}

	mut cif := ffi.Cif{}
	prep_cif_res := ffi.prep_cif(&cif, ffi.c_default_abi, ff_nargs, ff_rtype, unsafe { ff_types })
	if prep_cif_res != .ok {
		panic('the preparation of the call interface for "${ffi_fn.name}" failed at runtime.
	 This is an unknown state. The `ffi.prep_cif` function returned: ${prep_cif_res}.')
	}
	result := invoke(ffi_fn, &cif, ff_sym, unsafe { ff_values }, mut ctx)!

	for i in 0 .. ctx.prim_out_len {
		buf := unsafe { voidptr(&ctx.prim_out_bufs[i]) }
		write_pointer(ctx.prim_out_ptrs[i], read_primitive_from_c_buf(memory, buf, ctx.prim_out_kinds[i]))
	}

	unsafe {
		for buf in ctx.struct_buffers {
			free(buf)
		}
		if ctx.struct_buffers.cap > 0 {
			free(ctx.struct_buffers.data)
		}
	}
	return result
}

// TODO: this is a quick hack to "connect" V's garbage collector to W's memory allocations.
// This is needed since W's FFI loads libc dynamically and W can then allocate memory via e.g. `malloc` which the GC
// then has no knowledge about. This is problem for memory allocations done in W's builtin functionality, like
// the `array` type - W's VM needs to pass pointers back and forth which complicates memory handling.
// The goal is to have W be completely manually memory managed language.
//
// intercept_libc_mem connect W GC-aware allocator stubs (`__w_gc_*`) through V's `malloc`/`realloc_data` so V's GC know about them.
fn (mut f FFI) intercept_libc_mem(m &Memory, ffi_fn bc.FFISymbol, args []bc.Value) ?bc.Value {
	ffi_lib := ffi_fn.foreign.type as types.FFILib
	if ffi_lib.lib != 'libc' {
		return none
	}
	$if gcboehm ? {
		sym := ffi_fn.foreign.symbol
		match sym {
			'__w_gc_malloc' {
				n := args.arg_as_isize(0)
				if n <= 0 {
					return m.make_value(bc.Pointer.make(0))
				}
				buf := unsafe { malloc(n) }
				return m.make_value(bc.Pointer.make(u64(buf)))
			}
			'__w_gc_calloc' {
				num := args.arg_as_isize(0)
				size := args.arg_as_isize(1)
				total := num * size
				if total <= 0 {
					return m.make_value(bc.Pointer.make(0))
				}
				buf := unsafe { malloc(total) }
				return m.make_value(bc.Pointer.make(u64(buf)))
			}
			'__w_gc_realloc' {
				ptr := args.arg_as_ptr(0)
				n := args.arg_as_isize(1)
				new_buf := unsafe { realloc_data(&u8(voidptr(ptr)), 0, int(n)) }
				return m.make_value(bc.Pointer.make(u64(new_buf)))
			}
			'__w_gc_free' {
				// TODO: free W from the GC hell
				// NOTE: using free with GC enabled is a no-op in V currently, it does nothing...
				ptr := args.arg_as_ptr(0)
				if ptr != 0 {
					unsafe { free(voidptr(ptr)) }
				}
				return bc.c_nil_value
			}
			else {
				return none
			}
		}
	} $else {
		return none
	}
}
