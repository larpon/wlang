// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module vm

import ffi
import dl.loader
import os

// import w
import w.types
import w.bytecode as bc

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

const supported_system_libs = ['libc', 'libm']

fn get_default_paths_from_lib_name(lib string) []string {
	return match lib {
		'libc' {
			default_libc_paths
		}
		'libm' {
			default_libm_paths
		}
		else {
			panic('(${@FILE_LINE}) FFI dynamic system library "${lib}" has no default paths this should not happen')
		}
	}
}

// FFIStructTypeDesc holds a cached libffi aggregate type descriptor and its
// NULL-terminated elements array. Both must outlive any ffi.prep_cif / ffi.call
// that uses this type. Caching on FFI avoids repeated heap allocations in hot
// paths such as render loops.
struct FFIStructTypeDesc {
	ffi_type &ffi.Type = unsafe { nil } // pointer into a heap-alloc'd C.ffi_type
	elements []voidptr // NULL-terminated array of field ffi_type pointers
}

// FFICallCtx holds per-call state that must survive ffi.prep_cif and ffi.call.
// Stack-allocated in call(); goes out of scope once the FFI call returns.
struct FFICallCtx {
mut:
	ret_ffi_type   &ffi.Type = unsafe { nil } // return struct descriptor (set by rtype_for)
	struct_buffers []voidptr  // marshaled C-layout data buffers
	args           []bc.Value // original W arguments (for tracking allocation sizes)
}

fn ffi_arg_as_int(args []bc.Value, index int) int {
	if index >= args.len {
		return 0
	}
	arg := args[index]
	return match arg {
		int { arg }
		u64 { int(arg) }
		usize { int(arg) }
		i64 { int(arg) }
		else { 0 }
	}
}

pub struct FFI {
mut:
	system_libs       map[string]FFIDynLib
	user_libs         map[string]FFIDynLib
	struct_type_cache map[string]FFIStructTypeDesc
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

pub fn (mut f FFI) ensure_access(ffi_fn bc.FFIFn) ! {
	ffi_lib := if foreign_type := ffi_fn.type.foreign_type {
		foreign_type as types.FFILib
	} else {
		return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" type have no foreign type')
	}
	lib := ffi_lib.lib
	if _ := f.system_libs[lib] {
		return
	}
	if _ := f.user_libs[lib] {
		return
	}
	mut dyn_lib := FFIDynLib{}
	if ffi_lib.type == .system {
		if lib !in supported_system_libs {
			return error('(${@FILE_LINE}) FFI dynamic system library "${lib}" is not supported')
		}
		dyn_lib.loader = loader.get_or_create_dynamic_lib_loader(
			key: lib // e.g. 'libc'
			// env_path: 'LIB_PATH'
			paths: get_default_paths_from_lib_name(lib)
		) or {
			return error('(${@FILE_LINE}) loading FFI dynamic library "${lib}" failed: ${err.msg()}')
		}
		f.system_libs[lib] = dyn_lib
	} else {
		// .user: lib holds a relative path (e.g. './libSDL3.so'), resolved against cwd (project root)
		abs_path := os.abs_path(lib)
		dyn_lib.loader = loader.get_or_create_dynamic_lib_loader(
			key:   lib
			paths: [abs_path]
		) or {
			return error('(${@FILE_LINE}) loading FFI user library "${lib}" (resolved: "${abs_path}") failed: ${err.msg()}')
		}
		f.user_libs[lib] = dyn_lib
	}
}

fn (mut f FFI) resolve_sym(ffi_fn bc.FFIFn) !voidptr {
	ffi_lib := if foreign_type := ffi_fn.type.foreign_type {
		foreign_type as types.FFILib
	} else {
		return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" type have no foreign type')
	}
	mut ffi_dyn_lib := if ffi_lib.type == .system {
		f.system_libs[ffi_lib.lib] or {
			return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" not found in system dynamic libraries')
		}
	} else {
		f.user_libs[ffi_lib.lib] or {
			return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" not found in user dynamic libraries')
		}
	}
	mut dl_loader := ffi_dyn_lib.loader
	ff_sym := dl_loader.get_sym(ffi_fn.name) or {
		return error('(${@FILE_LINE}) FFI loader could not load "${ffi_fn.name}" from ${dl_loader.key}: ${err.msg()}.
Usually this is because the library could not be found. The following list of locations was searched: ${dl_loader.paths}')
	}
	assert !isnil(ff_sym), 'The symbol for ${ffi_fn.name} was not loaded correctly by the `dl` module...'
	return ff_sym
}

// primitive_ffi_type_ref returns the libffi Type pointer for a W primitive.
// Shared by rtype_for and get_cached_or_make_struct_ffi_type to avoid duplication.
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

// get_cached_or_make_struct_ffi_type builds (or retrieves from cache) the libffi aggregate
// type descriptor for a W struct.
// TODO: Only structs with primitive fields are supported; nested structs return an error.
fn (mut f FFI) get_cached_or_make_struct_ffi_type(struct_type types.Struct) !&ffi.Type {
	if cached := f.struct_type_cache[struct_type.ident] {
		return cached.ffi_type
	}

	// Build a NULL-terminated elements array (one pointer per field + terminator).
	mut elements := []voidptr{len: struct_type.fields.len + 1, init: unsafe { nil }}
	for i, field in struct_type.fields {
		if field.type !is types.Primitive {
			return error('(${@FILE_LINE}) FFI struct "${struct_type.ident}" field "${field.ident}": only primitive fields are supported (nested structs not yet implemented)')
		}
		prim := field.type as types.Primitive
		elements[i] = voidptr(primitive_ffi_type_ref(prim)!)
	}
	elements[struct_type.fields.len] = unsafe { nil }

	// Heap-allocate the C.ffi_type descriptor; must outlive all uses.
	ffi_t := ffi.make_struct_type(elements.data)

	f.struct_type_cache[struct_type.ident] = FFIStructTypeDesc{
		ffi_type: unsafe { &ffi.Type(voidptr(ffi_t)) }
		elements: elements
	}

	mut dummy := []usize{len: struct_type.fields.len}
	status := ffi.get_struct_offsets(ffi.c_default_abi, unsafe { &ffi.Type(voidptr(ffi_t)) },
		dummy.data)
	if status != .ok {
		return error('(${@FILE_LINE}) ffi.get_struct_offsets for "${struct_type.ident}" returned ${status}')
	}

	return unsafe { f.struct_type_cache[struct_type.ident].ffi_type }
}

// marshal_struct converts a W Struct value into a newly allocated C-ABI buffer.
// The caller must keep the returned pointer alive through ffi.call.
fn marshal_struct(s bc.Struct, struct_type types.Struct, ffi_t &ffi.Type) !voidptr {
	mut offsets := []usize{len: struct_type.fields.len}
	status := ffi.get_struct_offsets(ffi.c_default_abi, ffi_t, offsets.data)
	if status != .ok {
		return error('(${@FILE_LINE}) ffi.get_struct_offsets for "${struct_type.ident}" returned ${status}')
	}
	buf := unsafe { vcalloc(int(ffi.type_size(ffi_t))) }
	for i, field in struct_type.fields {
		w_val := s.get_field(field.ident) or { bc.Value(bc.c_nil) }
		prim := (field.type as types.Primitive).type
		offset := offsets[i]
		unsafe {
			ptr := voidptr(usize(buf) + offset)
			match prim {
				.f32 {
					*(&f32(ptr)) = match w_val {
						f64 { f32(f64(w_val)) }
						f32 { f32(w_val) }
						int { f32(int(w_val)) }
						else { f32(0) }
					}
				}
				.f64 {
					*(&f64(ptr)) = match w_val {
						f64 { f64(w_val) }
						f32 { f64(f32(w_val)) }
						int { f64(int(w_val)) }
						else { f64(0) }
					}
				}
				.int, .i32 {
					*(&i32(ptr)) = match w_val {
						int { i32(int(w_val)) }
						f64 { i32(f64(w_val)) }
						else { i32(0) }
					}
				}
				.u32 {
					*(&u32(ptr)) = match w_val {
						int { u32(int(w_val)) }
						f64 { u32(f64(w_val)) }
						else { u32(0) }
					}
				}
				.u64, .usize {
					*(&u64(ptr)) = match w_val {
						int { u64(int(w_val)) }
						u64 { u64(w_val) }
						usize { u64(usize(w_val)) }
						else { u64(0) }
					}
				}
				.bool {
					b := match w_val {
						bool { bool(w_val) }
						else { false }
					}
					*(&u8(ptr)) = if b { u8(1) } else { u8(0) }
				}
				.u8, .char {
					*(&u8(ptr)) = match w_val {
						int { u8(int(w_val)) }
						u8 { u8(w_val) }
						else { u8(0) }
					}
				}
				.i8 {
					*(&i8(ptr)) = match w_val {
						int { i8(int(w_val)) }
						else { i8(0) }
					}
				}
				.u16 {
					*(&u16(ptr)) = match w_val {
						int { u16(int(w_val)) }
						else { u16(0) }
					}
				}
				.i16 {
					*(&i16(ptr)) = match w_val {
						int { i16(int(w_val)) }
						else { i16(0) }
					}
				}
				.i64 {
					*(&i64(ptr)) = match w_val {
						int { i64(int(w_val)) }
						i64 { i64(w_val) }
						else { i64(0) }
					}
				}
				else {
					return error('(${@FILE_LINE}) unsupported field type "${prim}" in FFI struct "${struct_type.ident}.${field.ident}"')
				}
			}
		}
	}
	return buf
}

// unmarshal_struct reads a C-ABI buffer and returns a W Struct value.
fn unmarshal_struct(buf voidptr, struct_type types.Struct, ffi_t &ffi.Type) !bc.Value {
	mut offsets := []usize{len: struct_type.fields.len}
	ffi.get_struct_offsets(ffi.c_default_abi, ffi_t, offsets.data)
	mut s := bc.Struct{
		ident: struct_type.ident
	}
	for i, field in struct_type.fields {
		prim := (field.type as types.Primitive).type
		offset := offsets[i]
		unsafe {
			ptr := voidptr(usize(buf) + offset)
			val := match prim {
				.f32 {
					bc.Value(*(&f32(ptr)))
				}
				.f64 {
					bc.Value(*(&f64(ptr)))
				}
				.int, .i32 {
					bc.Value(int(*(&i32(ptr))))
				}
				.u32 {
					bc.Value(*(&u32(ptr)))
				}
				.u64, .usize {
					bc.Value(*(&u64(ptr)))
				}
				.bool {
					bc.Value(*(&u8(ptr)) != 0)
				}
				.u8, .char {
					bc.Value(*(&u8(ptr)))
				}
				.i8 {
					bc.Value(*(&i8(ptr)))
				}
				.u16 {
					bc.Value(*(&u16(ptr)))
				}
				.i16 {
					bc.Value(*(&i16(ptr)))
				}
				.i64 {
					bc.Value(*(&i64(ptr)))
				}
				else {
					return error('(${@FILE_LINE}) unsupported field type "${prim}" in FFI struct "${struct_type.ident}.${field.ident}"')
				}
			}
			s.set_field(field.ident, val)
		}
	}
	return bc.Value(s)
}

fn (mut f FFI) rtype_for(ffi_fn bc.FFIFn, mut ctx FFICallCtx) !&ffi.Type {
	fn_rt_type := ffi_fn.type.return_type or {
		// ffi.type_void_ref has size=0, but libffi's ffi_type_void has size=1
		// (GCC sizeof(void)=1). size=0 triggers initialize_aggregate which
		// fails because elements=nil, causing FFI_BAD_TYPEDEF. Use the real
		// C symbol directly.
		return unsafe { &ffi.Type(voidptr(&C.ffi_type_void)) }
	}

	if fn_rt_type is types.Pointer {
		return ffi.type_pointer_ref
	}
	if fn_rt_type is types.Struct {
		ffi_t := f.get_cached_or_make_struct_ffi_type(fn_rt_type as types.Struct)!
		ctx.ret_ffi_type = ffi_t
		return ffi_t
	}
	fn_rt := fn_rt_type as types.Primitive
	return primitive_ffi_type_ref(fn_rt)!
}

fn invoke(ffi_fn bc.FFIFn, cif &ffi.Cif, ff_sym voidptr, ff_values_ptr voidptr, mut ctx FFICallCtx) !bc.Value {
	fn_rt_type := ffi_fn.type.return_type or {
		ffi.call(cif, ff_sym, unsafe { nil }, ff_values_ptr)
		return bc.Value(bc.c_nil)
	}

	if fn_rt_type is types.Pointer {
		mut result := unsafe { nil }
		ffi.call(cif, ff_sym, &result, ff_values_ptr)
		return bc.Pointer.make(u64(result))
	}
	if fn_rt_type is types.Struct {
		ffi_t := ctx.ret_ffi_type
		if isnil(ffi_t) {
			return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}": struct return type descriptor not set in ctx - this is a bug')
		}
		buf := unsafe { vcalloc(int(ffi.type_size(ffi_t))) }
		ffi.call(cif, ff_sym, buf, ff_values_ptr)
		return unmarshal_struct(buf, fn_rt_type as types.Struct, ffi_t)!
	}
	fn_rt := fn_rt_type as types.Primitive
	return match fn_rt.type {
		.f32 {
			mut result := f32(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			bc.Value(result)
		}
		.f64 {
			mut result := f64(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			bc.Value(result)
		}
		.i8 {
			mut result := i8(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			bc.Value(result)
		}
		.u8 {
			mut result := u8(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			bc.Value(result)
		}
		.int, .i32 {
			mut result := int(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			bc.Value(result)
		}
		.u32 {
			mut result := u32(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			bc.Value(result)
		}
		.bool {
			mut result := u8(0)
			ffi.call(cif, ff_sym, &result, ff_values_ptr)
			bc.Value(result != 0)
		}
		else {
			error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" return type "${fn_rt}" not implemented (or supported)')
		}
	}
}

// Bit-cast f64 to u64, preserving the raw double bits for libffi.
fn f64_to_bits(v f64) u64 {
	return unsafe { *(&u64(voidptr(&v))) }
}

// Bit-cast f32 to the lower 32 bits of u64 for libffi (little-endian safe?).
fn f32_to_bits(v f32) u64 {
	return unsafe { u64(*(&u32(voidptr(&v)))) }
}

fn (mut f FFI) gen_ffi_arg(ffi_fn bc.FFIFn, args []bc.Value, offset int, mut ff_types []&ffi.Type, mut val_store []u64, mut ff_values []voidptr, mut ctx FFICallCtx) ! {
	param := ffi_fn.type.params[offset]
	arg := args[offset]

	if param.type is types.Pointer {
		inner := (param.type as types.Pointer).type
		// Pointer-to-struct: a W Struct is passed where &StructType is expected.
		// Marshal it to a C-layout buffer and pass the buffer address as the pointer.
		if arg is bc.Struct {
			if inner !is types.Struct {
				return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" arg "${param.ident}": W Struct passed for pointer type "${inner.ident()}" - expected pointer-to-struct declaration')
			}
			struct_type := inner as types.Struct
			ffi_t := f.get_cached_or_make_struct_ffi_type(struct_type)!
			buf := marshal_struct(arg as bc.Struct, struct_type, ffi_t)!
			ctx.struct_buffers << buf
			ff_types[offset] = ffi.type_pointer_ref
			val_store[offset] = u64(buf) // ff_values[offset] set by caller via &val_store
			return
		}
		ff_types[offset] = ffi.type_pointer_ref
		val_store[offset] = if arg is bc.Nil {
			u64(0)
		} else {
			u64(arg as bc.Pointer)
		}
		return
	}

	// Struct by value: marshal to C-layout buffer; set ff_values[i] directly.
	if param.type is types.Struct {
		if arg !is bc.Struct {
			return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" arg "${param.ident}": expected a W Struct value for struct-by-value parameter')
		}
		struct_type := param.type as types.Struct
		ffi_t := f.get_cached_or_make_struct_ffi_type(struct_type)!
		buf := marshal_struct(arg as bc.Struct, struct_type, ffi_t)!
		ctx.struct_buffers << buf
		ff_types[offset] = ffi_t
		ff_values[offset] = buf // bypass val_store; libffi reads struct bytes directly
		return
	}

	arg_t := param.type as types.Primitive
	match arg_t.type {
		.f32 {
			ff_arg := f32(match arg {
				f32 { arg }
				f64 { arg }
				int { arg }
				else { 0 }
			})
			val_store[offset] = f32_to_bits(ff_arg)
			ff_types[offset] = ffi.type_f32_ref
		}
		.f64 {
			ff_arg := f64(match arg {
				f64 { arg }
				int { arg }
				else { 0 }
			})
			val_store[offset] = f64_to_bits(ff_arg)
			ff_types[offset] = ffi.type_f64_ref
		}
		.i8 {
			val_store[offset] = u64(match arg {
				int { i8(arg) }
				f64 { i8(f64(arg)) }
				else { i8(0) }
			})
			ff_types[offset] = ffi.type_u8_ref
		}
		.u8 {
			val_store[offset] = u64(match arg {
				int { u8(arg) }
				f64 { u8(f64(arg)) }
				else { u8(0) }
			})
			ff_types[offset] = ffi.type_u8_ref
		}
		.int, .i32 {
			val_store[offset] = u64(match arg {
				int { int(arg) }
				f64 { int(f64(arg)) }
				else { int(0) }
			})
			ff_types[offset] = ffi.type_i32_ref
		}
		.u32 {
			val_store[offset] = u64(match arg {
				int { u32(arg) }
				f64 { u32(f64(arg)) }
				else { u32(0) }
			})
			ff_types[offset] = ffi.type_u32_ref
		}
		.isize, .i64 {
			val_store[offset] = u64(match arg {
				int { i64(arg) }
				i64 { i64(arg) }
				isize { i64(isize(arg)) }
				else { i64(0) }
			})
			ff_types[offset] = ffi.type_i64_ref
		}
		.usize, .u64 {
			val_store[offset] = match arg {
				int { u64(int(arg)) }
				u64 { u64(arg) }
				usize { u64(usize(arg)) }
				else { u64(0) }
			}
			ff_types[offset] = ffi.type_u64_ref
		}
		else {
			return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" argument "${param.ident}" type "${arg_t.ident()}" not implemented (or supported)')
		}
	}
}

pub fn (mut f FFI) call(ffi_fn bc.FFIFn, args []bc.Value) !bc.Value {
	ff_sym := f.resolve_sym(ffi_fn)!
	ff_nargs := u32(ffi_fn.type.params.len)
	assert ff_nargs == args.len

	mut ctx := FFICallCtx{}
	ff_rtype := f.rtype_for(ffi_fn, mut ctx)!

	// Parallel arrays for libffi: type refs and raw value storage.
	// val_store is heap-backed so &val_store[i] pointers stay stable through ffi.prep_cif and ffi.call.
	mut ff_types := []&ffi.Type{len: int(ff_nargs), init: unsafe { nil }}
	mut val_store := []u64{len: int(ff_nargs)}
	// Pre-allocated; gen_ffi_arg sets ff_values[i] directly for struct-by-value args.
	mut ff_values := []voidptr{len: int(ff_nargs), init: unsafe { nil }}

	for i in 0 .. int(ff_nargs) {
		f.gen_ffi_arg(ffi_fn, args, i, mut ff_types, mut val_store, mut ff_values, mut
			ctx)!
	}

	// For args not set by gen_ffi_arg (primitives and pointer args including
	// pointer-to-struct), point ff_values[i] into val_store[i].
	for i in 0 .. int(ff_nargs) {
		if isnil(ff_values[i]) {
			ff_values[i] = unsafe { &val_store[i] }
		}
	}

	mut cif := ffi.Cif{}
	prep_cif_res := ffi.prep_cif(&cif, ffi.c_default_abi, ff_nargs, ff_rtype, ff_types.data)
	if prep_cif_res != .ok {
		panic('the preparation of the call interface for "${ffi_fn.name}" failed at runtime.
	 This is an unknown state. The `ffi.prep_cif` function returned: ${prep_cif_res}.')
	}
	return invoke(ffi_fn, &cif, ff_sym, ff_values.data, mut ctx)!
}
