// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

libdl :: $system_library 'libc'
$c libdl {
	#include <dlfcn.h>
	$flag .ld -ldl
}

kernel32 :: $system_library 'kernel32'
$c kernel32 {
	#define WIN32_LEAN_AND_MEAN
	#include <windows.h>
	$flag .ld -lkernel32
}

fn c_dlopen(filename &char, flags int) &void $foreign libdl 'dlopen'

fn c_dlsym(handle &void, symbol &char) &void $foreign libdl 'dlsym'

fn c_dlclose(handle &void) int $foreign libdl 'dlclose'

fn c_dlerror() &char $foreign libdl 'dlerror'

fn c_load_library_w(filename &u16) &void $foreign kernel32 'LoadLibraryW'

fn c_get_proc_address(handle &void, procname &char) &void $foreign kernel32 'GetProcAddress'

fn c_free_library(handle &void) int $foreign kernel32 'FreeLibrary'

fn c_get_last_error() u32 $foreign kernel32 'GetLastError'

// c_dl_ext is the platform dependent shared library file extension.
pub c_dl_ext :: $if @os.windows { '.dll' } $else $if @os.macos || @os.ios { '.dylib' } $else { '.so' }

// The C `RTLD_*` flag values for `open`, per platform. Windows ignores flags.
pub c_rtld_lazy :: $if @os.windows { 0 } $else { 1 }
pub c_rtld_now :: $if @os.windows { 0 } $else { 2 }
pub c_rtld_global :: $if @os.windows { 0 } $else $if @os.macos || @os.ios { 8 } $else { 256 }
pub c_rtld_local :: $if @os.windows { 0 } $else $if @os.macos || @os.ios { 4 } $else { 0 }
pub c_rtld_nodelete :: $if @os.windows { 0 } $else $if @os.macos || @os.ios { 128 } $else { 4096 }
pub c_rtld_noload :: $if @os.windows { 0 } $else $if @os.macos || @os.ios { 16 } $else { 4 }

// get_shared_library_extension returns the platform dependent shared library extension,
// i.e. `.dll` on Windows, `.dylib` on macOS and `.so` on other unixes.
@[inline]
pub fn get_shared_library_extension() string {
	return c_dl_ext
}

// get_libname returns `libname` with the platform specific shared library extension appended.
@[inline]
pub fn get_libname(libname string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	return '${libname}${c_dl_ext}'@(alloc)
}

// open loads the dynamic shared object at `filename` and returns its handle, or `nil`.
pub fn open(filename string, flags int) &void {
	$if @os.windows {
		return c_load_library_w(filename.to_wide())
	} $else {
		return c_dlopen(&char(filename.str), flags)
	}
}

// close unloads the shared object `handle` and returns `true` on success.
pub fn close(handle &void) bool {
	$if @os.windows {
		return c_free_library(handle) != 0
	} $else {
		return c_dlclose(handle) == 0
	}
}

// sym returns the address of `symbol` in the shared object `handle`, or `nil`.
pub fn sym(handle &void, symbol string) &void {
	$if @os.windows {
		return c_get_proc_address(handle, &char(symbol.str))
	} $else {
		return c_dlsym(handle, &char(symbol.str))
	}
}

// dlerror returns a text diagnostic for the most recent `dl` failure, or an empty string.
// On Windows it is the `GetLastError` code, which is function specific.
pub fn dlerror(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	$if @os.windows {
		return 'error code ${c_get_last_error()}'@(alloc)
	} $else {
		s :: c_dlerror()
		if s == nil {
			return ''
		}
		// NOTE: libc `dlerror` requires the result be copied.
		return cstring_to_wstring(&u8(s), alloc)
	}
}

// open_opt loads the dynamic shared object at `filename`, or errors with the `dl` diagnostic.
pub fn open_opt(filename string, flags int, a mem.Allocator) !&void {
	handle :: open(filename, flags)
	if handle == nil {
		return error(dlerror(a))
	}
	return handle
}

// sym_opt returns the address of `symbol` in the shared object `handle`, or errors with
// the `dl` diagnostic.
pub fn sym_opt(handle &void, symbol string, a mem.Allocator) !&void {
	sym_handle :: sym(handle, symbol)
	if sym_handle == nil {
		return error(dlerror(a))
	}
	return sym_handle
}
