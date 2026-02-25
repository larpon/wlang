module vm

import ffi
import dl.loader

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

pub fn (mut f FFI) call(ffi_fn bc.FFIFn, args []bc.Value) !bc.Value {
	ffi_lib := if foreign_type := ffi_fn.type.foreign_type {
		foreign_type as types.FFILib
	} else {
		return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" type have no foreign type')
	}
	lib := ffi_lib.lib
	mut ffi_dyn_lib := f.system_libs[lib] or {
		return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" not found in dynamic libraries')
	}

	func := ffi_fn.name
	mut dl_loader := ffi_dyn_lib.loader
	ff_sym := dl_loader.get_sym(func) or {
		return error('(${@FILE_LINE}) FFI loader could not load "${func}" from ${dl_loader.key}: ${err.msg()}.
Usually this is because the library could not be found. The following list of locations was searched: ${dl_loader.paths}')
	}
	assert !isnil(ff_sym), 'The symbol for ${func} was not loaded correctly by the `dl` module...'

	ff_nargs := u32(ffi_fn.type.params.len)
	assert ff_nargs == args.len

	ff_rtype := if fn_rt_type := ffi_fn.type.return_type {
		if fn_rt_type is types.Pointer {
			ffi.type_pointer_ref
		} else {
			fn_rt := fn_rt_type as types.Primitive
			match fn_rt.type {
				.f64 {
					ffi.type_f64_ref
				}
				.int {
					// TODO: this is dependent on... stuff
					ffi.type_i32_ref
				}
				.i32 {
					ffi.type_i32_ref
				}
				.u32 {
					ffi.type_u32_ref
				}
				else {
					return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" return type "${fn_rt.ident()}" not implemented (or supported)')
				}
			}
		}
	} else {
		// ffi.type_void_ref has size=0, but libffi's ffi_type_void has size=1
		// (GCC sizeof(void)=1). size=0 triggers initialize_aggregate which
		// fails because elements=nil, causing FFI_BAD_TYPEDEF. Use the real
		// C symbol directly.
		unsafe { &ffi.Type(voidptr(&C.ffi_type_void)) }
	}

	// dump(ffi_fn)
	// dump(args)

	// Declare at function scope so ff_args_ptr/ff_values_ptr remain valid
	// when ffi.prep_cif and ffi.call are invoked (match-arm locals would be dangling).
	mut ff_args_1 := unsafe { [1]&ffi.Type{} }
	mut ff_values_1 := unsafe { [1]voidptr{} }
	mut ff_args_2 := unsafe { [2]&ffi.Type{} }
	mut ff_values_2 := unsafe { [2]voidptr{} }
	// Value storage at function scope: ff_values[i] points here, keeping arg data live.
	mut ff_val_store := [2]u64{}

	mut ff_args_ptr := unsafe { nil }
	mut ff_values_ptr := unsafe { nil }

	match ff_nargs {
		1 {
			mut tmp_args, mut tmp_values := gen_1_ffi_args(ffi_fn, args, mut ff_val_store)!
			unsafe {
				ff_args_1 = tmp_args
				ff_values_1 = tmp_values
			}
			ff_args_ptr = unsafe { &ff_args_1 }
			ff_values_ptr = unsafe { &ff_values_1 }
		}
		2 {
			mut tmp_args, mut tmp_values := gen_2_ffi_args(ffi_fn, args, mut ff_val_store)!
			unsafe {
				ff_args_2 = tmp_args
				ff_values_2 = tmp_values
			}
			ff_args_ptr = unsafe { &ff_args_2 }
			ff_values_ptr = unsafe { &ff_values_2 }
		}
		else {
			return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" support for ${ff_nargs} not implemented (or supported)')
		}
	}

	mut cif := ffi.Cif{}
	// Initialize the cif
	prep_cif_res := ffi.prep_cif(&cif, ffi.c_default_abi, ff_nargs, ff_rtype, ff_args_ptr)
	if prep_cif_res == .ok {
		if fn_rt_type := ffi_fn.type.return_type {
			if fn_rt_type is types.Pointer {
				mut ffi_result := unsafe { nil }
				ffi.call(&cif, ff_sym, &ffi_result, ff_values_ptr)
				return bc.Value(bc.Pointer(u64(ffi_result)))
			}
			fn_rt := fn_rt_type as types.Primitive
			return match fn_rt.type {
				.f64 {
					mut ffi_result := f64(0)
					ffi.call(&cif, ff_sym, &ffi_result, ff_values_ptr)
					bc.Value(ffi_result)
				}
				.int, .i32 {
					mut ffi_result := int(0)
					ffi.call(&cif, ff_sym, &ffi_result, ff_values_ptr)
					bc.Value(ffi_result)
				}
				.u32 {
					mut ffi_result := u32(0)
					ffi.call(&cif, ff_sym, &ffi_result, ff_values_ptr)
					bc.Value(ffi_result)
				}
				else {
					error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" return type "${fn_rt}" not implemented (or supported)')
				}
			}
		} else {
			ffi.call(&cif, ff_sym, unsafe { nil }, ff_values_ptr)
			return bc.Value(bc.c_nil)
		}
	} else {
		panic('the preparation of the call interface for "${func}" failed at runtime.
	 This is an unknown state. The `ffi.prep_cif` function returned: ${prep_cif_res}.')
	}
	return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" failed. Debugging is probably needed')
}

fn gen_ffi_args_offset(ffi_fn bc.FFIFn, args []bc.Value, offset int, mut val_store [2]u64) !([1]&ffi.Type, [1]voidptr) {
	mut ff_args := unsafe { [1]&ffi.Type{} }
	mut ff_values := unsafe { [1]voidptr{} }

	// Initialize the argument info vector(s) (type + value)
	param := ffi_fn.type.params[offset]
	arg := args[offset]

	if param.type is types.Pointer {
		val_store[offset] = match arg {
			bc.Pointer { u64(arg) }
			u64 { u64(arg) }
			bc.Nil { u64(0) }
			else { u64(0) }
		}
		ff_args[0] = ffi.type_pointer_ref
		ff_values[0] = unsafe { &val_store[offset] }
		return ff_args, ff_values
	}

	arg_t := param.type as types.Primitive
	match arg_t.type {
		.f64 {
			mut ff_arg := match arg {
				f64 { f64(arg) }
				int { f64(int(arg)) }
				else { f64(0) }
			}
			// Bit-cast f64 into val_store so libffi reads the correct double via *(double*)ptr
			val_store[offset] = unsafe { *(&u64(voidptr(&ff_arg))) }
			ff_args[0] = ffi.type_f64_ref
			ff_values[0] = unsafe { &val_store[offset] }
			return ff_args, ff_values
		}
		.int {
			val_store[offset] = u64(match arg {
				int { int(arg) }
				f64 { int(f64(arg)) }
				else { int(0) }
			})
			ff_args[0] = ffi.type_i32_ref
			ff_values[0] = unsafe { &val_store[offset] }
			return ff_args, ff_values
		}
		.u32 {
			val_store[offset] = u64(match arg {
				int { u32(arg) }
				f64 { u32(f64(arg)) }
				else { u32(0) }
			})
			ff_args[0] = ffi.type_u32_ref
			ff_values[0] = unsafe { &val_store[offset] }
			return ff_args, ff_values
		}
		.usize, .u64 {
			val_store[offset] = match arg {
				int { u64(int(arg)) }
				u64 { u64(arg) }
				usize { u64(usize(arg)) }
				else { u64(0) }
			}
			ff_args[0] = ffi.type_u64_ref
			ff_values[0] = unsafe { &val_store[offset] }
			return ff_args, ff_values
		}
		else {
			return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" argument "${param.ident}" type "${arg_t.ident()}" not implemented (or supported)')
		}
	}
	return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" argument "${param.ident}" unreachable')
}

fn gen_1_ffi_args(ffi_fn bc.FFIFn, args []bc.Value, mut val_store [2]u64) !([1]&ffi.Type, [1]voidptr) {
	ff_args, ff_values := gen_ffi_args_offset(ffi_fn, args, 0, mut val_store)!
	return ff_args, ff_values
}

fn gen_2_ffi_args(ffi_fn bc.FFIFn, args []bc.Value, mut val_store [2]u64) !([2]&ffi.Type, [2]voidptr) {
	mut ff_args := unsafe { [2]&ffi.Type{} }
	mut ff_values := unsafe { [2]voidptr{} }

	ff_args_0, ff_values_0 := gen_ffi_args_offset(ffi_fn, args, 0, mut val_store)!
	ff_args_1, ff_values_1 := gen_ffi_args_offset(ffi_fn, args, 1, mut val_store)!

	unsafe {
		ff_args[0] = ff_args_0[0]
		ff_values[0] = ff_values_0[0]
		// --------------
		ff_args[1] = ff_args_1[0]
		ff_values[1] = ff_values_1[0]
	}
	return ff_args, ff_values
}
