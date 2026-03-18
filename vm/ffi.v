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
	// 'C:\\Windows\\System32\\shell32.dll',
	// 'shell32',
]

const default_libsdl_paths = [
	'/usr/lib/libSDL3.so',
	'${@VMODROOT}/libSDL3.so',
]

const supported_system_libs = ['libc', 'libm', 'libsdl']

fn get_default_paths_from_lib_name(lib string) []string {
	return match lib {
		'libc' {
			default_libc_paths
		}
		'libm' {
			default_libm_paths
		}
		'libsdl' {
			// Also search next to the running executable at runtime
			exe_dir := os.dir(os.executable())
			mut paths := [os.join_path(exe_dir, 'libSDL3.so')]
			paths << default_libsdl_paths
			paths
		}
		else {
			panic('(${@FILE_LINE}) FFI dynamic system library "${lib}" has no default paths this should not happen')
		}
	}
}

pub struct FFI {
mut:
	system_libs map[string]FFIDynLib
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
			return error('(${@FILE_LINE}) loading FFI dynmaic library "${lib}" failed: ${err.msg()}')
		}
	} else {
		return error('(${@FILE_LINE}) FFI function type "${ffi_lib.type}" is not implemented yet')
	}
	f.system_libs[lib] = dyn_lib
}

fn (mut f FFI) resolve_sym(ffi_fn bc.FFIFn) !voidptr {
	ffi_lib := if foreign_type := ffi_fn.type.foreign_type {
		foreign_type as types.FFILib
	} else {
		return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" type have no foreign type')
	}
	mut ffi_dyn_lib := f.system_libs[ffi_lib.lib] or {
		return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" not found in dynamic libraries')
	}
	mut dl_loader := ffi_dyn_lib.loader
	ff_sym := dl_loader.get_sym(ffi_fn.name) or {
		return error('(${@FILE_LINE}) FFI loader could not load "${ffi_fn.name}" from ${dl_loader.key}: ${err.msg()}.
Usually this is because the library could not be found. The following list of locations was searched: ${dl_loader.paths}')
	}
	assert !isnil(ff_sym), 'The symbol for ${ffi_fn.name} was not loaded correctly by the `dl` module...'
	return ff_sym
}

fn rtype_for(ffi_fn bc.FFIFn) !&ffi.Type {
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
	fn_rt := fn_rt_type as types.Primitive
	return match fn_rt.type {
		.f64 {
			ffi.type_f64_ref
		}
		.int, .i32 {
			// TODO: this is dependent on... stuff
			ffi.type_i32_ref
		}
		.u32 {
			ffi.type_u32_ref
		}
		.bool {
			ffi.type_u8_ref
		}
		else {
			error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" return type "${fn_rt.ident()}" not implemented (or supported)')
		}
	}
}

fn invoke(ffi_fn bc.FFIFn, cif &ffi.Cif, ff_sym voidptr, ff_values_ptr voidptr) !bc.Value {
	fn_rt_type := ffi_fn.type.return_type or {
		ffi.call(cif, ff_sym, unsafe { nil }, ff_values_ptr)
		return bc.Value(bc.c_nil)
	}

	if fn_rt_type is types.Pointer {
		mut result := unsafe { nil }
		ffi.call(cif, ff_sym, &result, ff_values_ptr)
		return bc.Value(bc.Pointer(u64(result)))
	}
	fn_rt := fn_rt_type as types.Primitive
	return match fn_rt.type {
		.f64 {
			mut result := f64(0)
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

fn gen_ffi_arg(ffi_fn bc.FFIFn, args []bc.Value, offset int, mut ff_types []&ffi.Type, mut val_store []u64) ! {
	param := ffi_fn.type.params[offset]
	arg := args[offset]

	if param.type is types.Pointer {
		ff_types[offset] = ffi.type_pointer_ref
		val_store[offset] = if args[offset] is bc.Nil {
			u64(0)
		} else {
			u64(args[offset] as bc.Pointer)
		}
		return
	}

	arg_t := param.type as types.Primitive
	match arg_t.type {
		.f64 {
			ff_arg := match arg {
				f64 { f64(arg) }
				int { f64(int(arg)) }
				else { f64(0) }
			}
			val_store[offset] = f64_to_bits(ff_arg)
			ff_types[offset] = ffi.type_f64_ref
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
	ff_rtype := rtype_for(ffi_fn)!

	// Parallel arrays for libffi: type refs and raw value storage.
	// val_store is heap-backed so &val_store[i] pointers stay stable
	// through ffi.prep_cif and ffi.call.
	mut ff_types := []&ffi.Type{len: int(ff_nargs), init: unsafe { nil }}
	mut val_store := []u64{len: int(ff_nargs)}
	for i in 0 .. int(ff_nargs) {
		gen_ffi_arg(ffi_fn, args, i, mut ff_types, mut val_store)!
	}

	// ff_values[i] points to val_store[i] so libffi can read each arg.
	mut ff_values := []voidptr{len: int(ff_nargs), init: unsafe { nil }}
	for i in 0 .. int(ff_nargs) {
		ff_values[i] = unsafe { &val_store[i] }
	}

	mut cif := ffi.Cif{}
	prep_cif_res := ffi.prep_cif(&cif, ffi.c_default_abi, ff_nargs, ff_rtype, ff_types.data)
	if prep_cif_res != .ok {
		panic('the preparation of the call interface for "${ffi_fn.name}" failed at runtime.
	 This is an unknown state. The `ffi.prep_cif` function returned: ${prep_cif_res}.')
	}
	return invoke(ffi_fn, &cif, ff_sym, ff_values.data)!
}
