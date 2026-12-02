// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import dl

libffi :: $system_library 'libffi'
$c libffi {
	#if defined(__APPLE__)
	#include <ffi/ffi.h>
	#else
	#include <ffi.h>
	#endif
	$flag .ld -lffi
}

fn c_ffi_prep_cif(cif &void, abi int, nargs u32, rtype &void, atypes &void) int $foreign libffi 'ffi_prep_cif'

fn c_ffi_prep_cif_var(cif &void, abi int, nfixed u32, ntotal u32, rtype &void, atypes &void) int $foreign libffi 'ffi_prep_cif_var'

fn c_ffi_call(cif &void, fn_ptr &void, rvalue &void, avalue &void) $foreign libffi 'ffi_call'

fn c_ffi_closure_alloc(size usize, code &&void) &void $foreign libffi 'ffi_closure_alloc'

fn c_ffi_closure_free(closure &void) $foreign libffi 'ffi_closure_free'

fn c_ffi_prep_closure_loc(closure &void, cif &void, fun &void, user_data &void, codeloc &void) int $foreign libffi 'ffi_prep_closure_loc'

// The C `FFI_OK` status `prep_cif` returns on success.
pub c_ok :: 0

// The default ABI value, `FFI_DEFAULT_ABI`: `FFI_UNIX64` on x86-64 unix, `FFI_VFP` on 32-bit ARM (hard float),
// `FFI_SYSV` elsewhere.
pub c_default_abi :: $if @arch.amd64 {
	$if @os.windows {
		1
	} $else {
		2
	}
} $else $if @arch.arm32 {
	2
} $else { 1 }

pub c_cif_size :: 64

pub c_closure_size :: 128

// __ffi_handle caches the loaded libffi shared object.
__ffi_handle := &void(nil)

// lib_handle returns the `dl` handle of libffi, loading it on first use, or `nil`.
pub fn lib_handle() &void {
	if __ffi_handle != nil {
		return __ffi_handle
	}
	names :: $if @os.windows {
		[4]string{'libffi-8.dll', 'libffi-7.dll', 'libffi.dll', 'ffi.dll'}
	} $else {
		[4]string{'libffi${dl.c_dl_ext}', 'libffi${dl.c_dl_ext}.8', 'libffi${dl.c_dl_ext}.7', 'libffi${dl.c_dl_ext}.6'}
	}
	for name in names {
		h :: dl.open(name, dl.c_rtld_lazy)
		if h != nil {
			__ffi_handle = h
			return h
		}
	}
	return nil
}

$if @os.android || @d.ffi_static {
	// on, for example, Android libffi is linked statically into Android apps (`-d ffi_static`) so we define the descriptors here + a lookup function
	ffi_type_void_c :u8: $foreign libffi 'ffi_type_void'
	ffi_type_uint8_c :u8: $foreign libffi 'ffi_type_uint8'
	ffi_type_sint8_c :u8: $foreign libffi 'ffi_type_sint8'
	ffi_type_uint16_c :u8: $foreign libffi 'ffi_type_uint16'
	ffi_type_sint16_c :u8: $foreign libffi 'ffi_type_sint16'
	ffi_type_uint32_c :u8: $foreign libffi 'ffi_type_uint32'
	ffi_type_sint32_c :u8: $foreign libffi 'ffi_type_sint32'
	ffi_type_uint64_c :u8: $foreign libffi 'ffi_type_uint64'
	ffi_type_sint64_c :u8: $foreign libffi 'ffi_type_sint64'
	ffi_type_float_c :u8: $foreign libffi 'ffi_type_float'
	ffi_type_double_c :u8: $foreign libffi 'ffi_type_double'
	ffi_type_pointer_c :u8: $foreign libffi 'ffi_type_pointer'

	fn static_type_ref(symbol string) &void {
		return match symbol {
			'ffi_type_void' { &void(&ffi_type_void_c) }
			'ffi_type_uint8' { &void(&ffi_type_uint8_c) }
			'ffi_type_sint8' { &void(&ffi_type_sint8_c) }
			'ffi_type_uint16' { &void(&ffi_type_uint16_c) }
			'ffi_type_sint16' { &void(&ffi_type_sint16_c) }
			'ffi_type_uint32' { &void(&ffi_type_uint32_c) }
			'ffi_type_sint32' { &void(&ffi_type_sint32_c) }
			'ffi_type_uint64' { &void(&ffi_type_uint64_c) }
			'ffi_type_sint64' { &void(&ffi_type_sint64_c) }
			'ffi_type_float' { &void(&ffi_type_float_c) }
			'ffi_type_double' { &void(&ffi_type_double_c) }
			'ffi_type_pointer' { &void(&ffi_type_pointer_c) }
			else { nil }
		}
	}
}

// type_ref returns the address of the canonical `ffi_type_<name>` descriptor data symbol.
// libffi's own singletons are canonical, and a W struct value is not C layout on the VM
// backend, so the descriptors are never rebuilt as W values.
pub fn type_ref(symbol string) &void {
	$if @os.android || @d.ffi_static {
		return static_type_ref(symbol)
	}
	h := lib_handle()
	if h == nil {
		return nil
	}
	return dl.sym(h, symbol)
}

// prep_cif prepares a raw `ffi_cif` buffer for use with `call`: the `abi`, the argument
// count `nargs`, the return type `rtype` and the `&void` array `atypes` of argument type
// descriptors (see `type_ref`). Returns `c_ok` on success.
pub fn prep_cif(cif &void, abi int, nargs u32, rtype &void, atypes &void) int {
	return c_ffi_prep_cif(cif, abi, nargs, rtype, atypes)
}

// prep_cif_var prepares `cif` like `prep_cif` for a variadic C fn with `nfixed` fixed and `ntotal` arguments.
// It returns `c_ok` on success.
pub fn prep_cif_var(cif &void, abi int, nfixed u32, ntotal u32, rtype &void, atypes &void) int {
	return c_ffi_prep_cif_var(cif, abi, nfixed, ntotal, rtype, atypes)
}

// call invokes the function at `fn_ptr` using the interface prepared in `cif`. `rvalue`
// points at storage for the return value, `avalue` at an array of pointers to the
// argument values.
pub fn call(cif &void, fn_ptr &void, rvalue &void, avalue &void) {
	c_ffi_call(cif, fn_ptr, rvalue, avalue)
}

// closure_alloc allocates a `size` bytes closure and write its address to `code`, then return the closure, or `nil`.
pub fn closure_alloc(size usize, code &&void) &void {
	return c_ffi_closure_alloc(size, code)
}

// closure_free frees a closure allocated by `closure_alloc`.
pub fn closure_free(closure &void) {
	c_ffi_closure_free(closure)
}

// prep_closure_loc prepares `closure` at address `codeloc` and calls C ABI fn `fun(cif, ret, args, user_data)` in `cif`.
// prep_closure_loc returns `c_ok` on success.
pub fn prep_closure_loc(closure &void, cif &void, fun &void, user_data &void, codeloc &void) int {
	return c_ffi_prep_closure_loc(closure, cif, fun, user_data, codeloc)
}
