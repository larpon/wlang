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

const default_system_lib_paths = {
	'libc':       [
		$d('ffi_libc_path', '/usr/lib/libc.so.6'),
		'${@VMODROOT}/libc.so',
	]
	'libm':       [
		$d('ffi_libm_path', '/usr/lib/libm.so'),
		'/usr/lib/libm.so.6',
		'${@VMODROOT}/libm.so',
	]
	'libffi':     [
		$d('ffi_libffi_path', '/usr/lib/libffi.so.8'),
		'/usr/lib/libffi.so',
		'/usr/lib/libffi.dylib',
		'libffi-8.dll',
		'${@VMODROOT}/libffi.so',
	]
	'libsqlite3': [
		$d('ffi_libsqlite3_path', '/usr/lib/libsqlite3.so.0'),
		'/usr/lib/libsqlite3.so',
		'/usr/lib/x86_64-linux-gnu/libsqlite3.so.0',
		'/usr/lib/libsqlite3.dylib',
		'sqlite3.dll',
	]
	'msvcrt':     [
		$d('ffi_msvcrt_path', 'C:\\Windows\\System32\\msvcrt.dll'),
		'msvcrt.dll',
		'msvcrt',
	]
	'kernel32':   [
		$d('ffi_kernel32_path', 'C:\\Windows\\System32\\kernel32.dll'),
		'kernel32.dll',
		'kernel32',
	]
}

// FFIStructTypeDesc holds a cached libffi aggregate type descriptor and its
// NULL-terminated elements array. Both must outlive any ffi.prep_cif / ffi.call
// that uses this type.
struct FFIStructTypeDesc {
	ffi_type &ffi.Type = unsafe { nil } // pointer into a heap allocated C.ffi_type
	elements []voidptr // NULL-terminated array of field ffi_type pointers
mut:
	offsets []usize // libffi field offsets
}

// FFICallCtx holds per-call state that must survive ffi.prep_cif and ffi.call.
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
	// `&Struct`
	struct_out_bufs    []voidptr
	struct_out_ptrs    []bc.Pointer
	struct_out_types   []types.Struct
	struct_out_offsets [][]usize
}

// c_ffi_max_args is the number of `&Prim` param slots per FFI call.
const c_ffi_max_args = 16

// free frees certain resources that is owned by FFICallCtx.
fn (mut ctx FFICallCtx) free() {
	unsafe {
		for buf in ctx.struct_buffers {
			free(buf)
		}
		ctx.struct_buffers.free()
		ctx.struct_out_bufs.free()
		ctx.struct_out_ptrs.free()
		ctx.struct_out_types.free()
		ctx.struct_out_offsets.free()
	}
}

pub struct FFI {
mut:
	system_libs       map[string]FFIDynLib
	user_libs         map[string]FFIDynLib
	struct_type_cache map[string]FFIStructTypeDesc
	scratch_ff_types  [c_ffi_max_args]&ffi.Type
	scratch_val_store [c_ffi_max_args]u64
	scratch_ff_values [c_ffi_max_args]voidptr
	user_lib_resolver FFIUserLibResolver = unsafe { nil } // Resolve a dynamic library through this, if all else fails
	// Workaround guest `dlerror` (native W code using `dl`/`-ldl` *in the VM*)
	last_dl_error      string
	last_dl_error_read bool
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
		paths := default_system_lib_paths[lib] or {
			return error('(${@FILE_LINE}) FFI dynamic system library "${lib}" is not supported')
		}
		// NOTE: each VM owns a private DynamicLibLoader rather than going through
		// `loader.get_or_create_dynamic_lib_loader`. The shared registry's
		// `handle`/`sym_map` are not thread-safe and races there were tripping
		// the nil-symbol panic when VMs ran on parallel worker threads.
		dyn_lib.loader = &loader.DynamicLibLoader{
			key:   lib // e.g. 'libc'
			paths: paths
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

// write_fixed_array_to_c_buf writes `val`'s elements into the `fa` field at `offset` in `buf`.
fn write_fixed_array_to_c_buf(buf voidptr, offset usize, fa FFIFixedArray, val bc.Value) {
	if val.type == .nil {
		// An unset field. Use C default
		return
	}
	if val.type != .fixed_array {
		panic('(${@FILE_LINE}) FFI struct fixed array field holds a ${val.type} value, expected a fixed array')
	}
	elem_size := primitive_c_size(fa.prim) or { return }
	elements := val.as_fixed_array().elements
	for i in 0 .. fa.len {
		if i >= elements.len {
			break
		}
		ptr := unsafe { voidptr(usize(buf) + offset + usize(i * elem_size)) }
		write_primitive_to_c_buf(ptr, fa.prim, elements[i])
	}
}

// read_fixed_array_from_c_buf returns the `fa` field at `offset` in `buf` as a W fixed array.
fn read_fixed_array_from_c_buf(m &Memory, buf voidptr, offset usize, fa FFIFixedArray) bc.Value {
	elem_size := primitive_c_size(fa.prim) or { return bc.c_nil_value }
	mut elements := []bc.Value{cap: fa.len}
	for i in 0 .. fa.len {
		ptr := unsafe { voidptr(usize(buf) + offset + usize(i * elem_size)) }
		elements << read_primitive_from_c_buf(m, ptr, fa.prim)
	}
	return m.make_value(bc.FixedArray{
		elements: elements
	})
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
		.i64, .isize {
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

fn field_pointer_pointee(t types.Type) ?w.Type {
	if !t.is_ref() {
		return none
	}
	if t.refs() > 1 {
		return w.Type.void // `&&T` holds an address, not a value W can read natively
	}
	base := t.with_refs(0)
	if base is types.Primitive {
		return base.type
	}
	return w.Type.void
}

fn write_pointer_to_c_buf(buf voidptr, offset usize, val bc.Value) {
	addr := match val.type {
		.pointer {
			val.as_pointer().addr
		}
		.nil {
			u64(0)
		}
		else {
			panic('(${@FILE_LINE}) FFI struct pointer field holds a ${val.type} value, expected a pointer or `nil`')
		}
	}
	unsafe {
		*(&usize(voidptr(usize(buf) + offset))) = usize(addr)
	}
}

fn read_pointer_from_c_buf(m &Memory, buf voidptr, offset usize, pointee w.Type) bc.Value {
	addr := unsafe { *(&usize(voidptr(usize(buf) + offset))) }
	return m.make_value(bc.Pointer.make(u64(addr), type: pointee))
}

struct FFIFixedArray {
	prim w.Type
	len  int
}

fn field_fixed_array(t types.Type) ?FFIFixedArray {
	if t !is types.FixedArray {
		return none
	}
	fa := t as types.FixedArray
	if fa.refs > 0 {
		return none // `&[N]T` is a plain pointer, not an inline array
	}
	elem := fa.value_type
	if elem !is types.Primitive {
		return none
	}
	primitive_c_size((elem as types.Primitive).type) or { return none }
	return FFIFixedArray{
		prim: (elem as types.Primitive).type
		len:  fa.len
	}
}

// struct_ffi_desc builds (or retrieves from cache) the libffi `FFIStructTypeDesc` for a W struct.
// TODO: nested struct fields are not yet supported.
fn (mut f FFI) struct_ffi_desc(struct_type types.Struct) !FFIStructTypeDesc {
	if cached := f.struct_type_cache[struct_type.ident] {
		return cached
	}

	// Build a NULL-terminated elements array
	mut elements := []voidptr{cap: struct_type.fields.len + 1}
	mut field_element := []int{cap: struct_type.fields.len}
	for field in struct_type.fields {
		field_element << elements.len
		if _ := field_pointer_pointee(field.type) {
			elements << voidptr(ffi.type_pointer_ref)
			continue
		}
		if fa := field_fixed_array(field.type) {
			if fa.len < 1 {
				return error('(${@FILE_LINE}) FFI struct "${struct_type.ident}" field "${field.ident}": a fixed array field needs a length of 1 or more, got ${fa.len}')
			}
			elem_ref := voidptr(primitive_ffi_type_ref(types.Primitive{ type: fa.prim })!)
			for _ in 0 .. fa.len {
				elements << elem_ref
			}
			continue
		}
		prim := field_primitive_type(field.type) or {
			panic('TODO: (${@FILE_LINE}) FFI struct "${struct_type.ident}" field "${field.ident}": only pointer, primitive, enum and fixed array of primitive fields are supported')
		}
		elements << voidptr(primitive_ffi_type_ref(types.Primitive{ type: prim })!)
	}
	elements << unsafe { nil }

	ffi_t := unsafe { &ffi.Type(voidptr(ffi.make_struct_type(elements.data))) }
	mut elem_offsets := []usize{len: elements.len - 1}
	status := ffi.get_struct_offsets(ffi.c_default_abi, ffi_t, elem_offsets.data)
	if status != .ok {
		return error('(${@FILE_LINE}) ffi.get_struct_offsets for "${struct_type.ident}" returned ${status}')
	}
	mut offsets := []usize{len: struct_type.fields.len}
	for i in 0 .. struct_type.fields.len {
		offsets[i] = elem_offsets[field_element[i]]
	}

	desc := FFIStructTypeDesc{
		ffi_type: ffi_t
		elements: elements
		offsets:  offsets
	}
	f.struct_type_cache[struct_type.ident] = desc
	return desc
}

// marshal_struct converts a W Struct value into a newly allocated C-ABI buffer.
// NOTE: The caller must keep the returned pointer alive through the ffi.call.
fn marshal_struct(m &Memory, s bc.Struct, struct_type types.Struct, ffi_t &ffi.Type, offsets []usize) !voidptr {
	buf := unsafe { vcalloc(int(ffi.type_size(ffi_t))) }
	for i, field in struct_type.fields {
		if _ := field_pointer_pointee(field.type) {
			write_pointer_to_c_buf(buf, offsets[i], s.get_field(field.ident) or { bc.c_nil_value })
			continue
		}
		if fa := field_fixed_array(field.type) {
			write_fixed_array_to_c_buf(buf, offsets[i], fa, s.get_field(field.ident) or {
				bc.c_nil_value
			})
			continue
		}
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
fn unmarshal_struct(m &Memory, buf voidptr, struct_type types.Struct, offsets []usize) !bc.Value {
	mut s := bc.Struct{
		ident: struct_type.ident
	}
	for i, field in struct_type.fields {
		if pointee := field_pointer_pointee(field.type) {
			s.set_field(field.ident, read_pointer_from_c_buf(m, buf, offsets[i], pointee))
			continue
		}
		if fa := field_fixed_array(field.type) {
			s.set_field(field.ident, read_fixed_array_from_c_buf(m, buf, offsets[i], fa))
			continue
		}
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
	fn_rt_type := ffi_fn.fn_type().return_type or { return ffi.type_void_ref }

	if fn_rt_type.is_ref() {
		return ffi.type_pointer_ref
	}
	if fn_rt_type is types.Struct {
		desc := f.struct_ffi_desc(fn_rt_type)!
		ctx.ret_ffi_type = desc.ffi_type
		ctx.ret_offsets = desc.offsets
		return desc.ffi_type
	}
	return primitive_ffi_type_ref(fn_rt_type as types.Primitive)!
}

fn invoke(ffi_fn bc.FFISymbol, cif &ffi.Cif, ff_sym voidptr, ff_values_ptr voidptr, mut ctx FFICallCtx) !bc.Value {
	fn_rt_type := ffi_fn.fn_type().return_type or {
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
		buf := unsafe { vcalloc(int(ffi.type_size(ffi_t))) }
		ffi.call(cif, ff_sym, buf, ff_values_ptr)
		res := unmarshal_struct(ctx.memory, buf, fn_rt_type as types.Struct, ctx.ret_offsets)!
		unsafe { free(buf) }
		return res
	}

	// libffi (integer/bool/?) returns are always a full (u64) register.
	fn_rt := fn_rt_type as types.Primitive
	primitive_c_size(fn_rt.type) or {
		return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" return type "${fn_rt}" not implemented (or supported): ${err.msg()}')
	}
	mut result := u64(0)
	ffi.call(cif, ff_sym, &result, ff_values_ptr)
	return read_primitive_from_c_buf(ctx.memory, &result, fn_rt.type)
}

fn setup_prim_out_param(mut ctx FFICallCtx, inner types.Type, arg bc.Value, offset int, ff_types &&ffi.Type, val_store &u64) bool {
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

fn (mut f FFI) setup_struct_out_param(mut ctx FFICallCtx, param_type types.Type, arg bc.Value, offset int, ff_types &&ffi.Type, val_store &u64) !bool {
	if arg.type != .pointer || param_type !is types.Struct {
		return false
	}
	ptr_val := arg.as_pointer()
	deref := dereference_pointer(ptr_val)
	if deref.type != .struct {
		return false
	}
	struct_type := param_type as types.Struct
	desc := f.struct_ffi_desc(struct_type)!
	buf := marshal_struct(ctx.memory, deref.as_struct(), struct_type, desc.ffi_type, desc.offsets)!
	ctx.struct_buffers << buf // for freeing
	ctx.struct_out_bufs << buf
	ctx.struct_out_ptrs << ptr_val
	ctx.struct_out_types << struct_type
	ctx.struct_out_offsets << desc.offsets
	unsafe {
		ff_types[offset] = ffi.type_pointer_ref
		val_store[offset] = u64(buf)
	}
	return true
}

fn (mut f FFI) gen_ffi_arg(ffi_fn bc.FFISymbol, args []bc.Value, offset int, ff_types &&ffi.Type, val_store &u64, ff_values &voidptr, mut ctx FFICallCtx) ! {
	param := ffi_fn.fn_type().params[offset]
	arg := args[offset]

	if param.type.is_ref() {
		if arg.type == .struct {
			if param.type !is types.Struct {
				return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" arg "${param.ident}": W Struct passed for pointer type "${param.type.ident()}" - expected pointer-to-struct declaration')
			}
			struct_type := param.type as types.Struct
			desc := f.struct_ffi_desc(struct_type)!
			buf := marshal_struct(ctx.memory, arg.as_struct(), struct_type, desc.ffi_type,
				desc.offsets)!
			ctx.struct_buffers << buf
			unsafe {
				ff_types[offset] = ffi.type_pointer_ref
				val_store[offset] = u64(buf)
			}
			return
		}
		if f.setup_struct_out_param(mut ctx, param.type, arg, offset, ff_types, val_store)! {
			return
		}
		if setup_prim_out_param(mut ctx, param.type, arg, offset, ff_types, val_store) {
			return
		}
		unsafe {
			ff_types[offset] = ffi.type_pointer_ref
			val_store[offset] = if arg.type == .nil { u64(0) } else { arg.as_pointer().addr }
		}
		return
	}

	if param.type is types.Struct {
		if arg.type != .struct {
			return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" arg "${param.ident}": expected a W Struct value for struct-by-value parameter')
		}
		desc := f.struct_ffi_desc(param.type)!
		buf := marshal_struct(ctx.memory, arg.as_struct(), param.type, desc.ffi_type,
			desc.offsets)!
		ctx.struct_buffers << buf
		unsafe {
			ff_types[offset] = desc.ffi_type
			ff_values[offset] = buf
		}
		return
	}

	arg_t := param.type as types.Primitive
	primitive_c_size(arg_t.type) or {
		return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" argument "${param.ident}" type "${arg_t.ident()}" not implemented (or supported): ${err.msg()}')
	}
	unsafe {
		write_primitive_to_c_buf(&val_store[offset], arg_t.type, arg)
		ff_types[offset] = primitive_ffi_type_ref(arg_t)!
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
	if intercepted := f.intercept_libc_dl(memory, ffi_fn) {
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
	defer {
		ctx.free()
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
		f.gen_ffi_arg(ffi_fn, args, i, ff_types, val_store, ff_values, mut ctx)!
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
	f.note_libc_dl_error(ffi_fn)

	for i in 0 .. ctx.prim_out_len {
		buf := unsafe { voidptr(&ctx.prim_out_bufs[i]) }
		write_pointer(ctx.prim_out_ptrs[i], read_primitive_from_c_buf(memory, buf, ctx.prim_out_kinds[i]))
	}

	// `&Struct` to W struct
	for i in 0 .. ctx.struct_out_bufs.len {
		val := unmarshal_struct(memory, ctx.struct_out_bufs[i], ctx.struct_out_types[i],
			ctx.struct_out_offsets[i])!
		write_pointer(ctx.struct_out_ptrs[i], val)
	}

	return result
}

// note_libc_dl_error saves libc's `dl` diagnostic right after a guest `dlopen`/`dlsym`/`dlclose` call.
fn (mut f FFI) note_libc_dl_error(ffi_fn bc.FFISymbol) {
	ffi_lib := ffi_fn.foreign.type as types.FFILib
	if ffi_lib.type != .system || ffi_lib.lib != 'libc' {
		return
	}
	if ffi_fn.foreign.symbol !in ['dlopen', 'dlsym', 'dlclose'] {
		return
	}
	f.last_dl_error = dl.dlerror()
	f.last_dl_error_read = false
}

// intercept_libc_dl serves guest `dlerror` calls.
fn (mut f FFI) intercept_libc_dl(m &Memory, ffi_fn bc.FFISymbol) ?bc.Value {
	ffi_lib := ffi_fn.foreign.type as types.FFILib
	if ffi_lib.type != .system || ffi_lib.lib != 'libc' {
		return none
	}
	if ffi_fn.foreign.symbol != 'dlerror' {
		return none
	}
	if f.last_dl_error == '' || f.last_dl_error_read {
		return m.make_value(bc.Pointer.make(0))
	}
	f.last_dl_error_read = true
	return m.make_value(bc.Pointer.make(u64(f.last_dl_error.str)))
}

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
