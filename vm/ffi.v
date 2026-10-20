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
import w.target

fn C.gettid() int

const default_system_lib_paths = {
	'libc':       [
		$d('ffi_libc_path', '/usr/lib/libc.so.6'),
		'libc.so.6',
		'${@VMODROOT}/libc.so',
		'ucrtbase.dll',
		'msvcrt.dll',
	]
	'libm':       [
		$d('ffi_libm_path', '/usr/lib/libm.so'),
		'/usr/lib/libm.so.6',
		'libm.so.6',
		'${@VMODROOT}/libm.so',
		'ucrtbase.dll',
		'msvcrt.dll',
	]
	'libpthread': [
		$d('ffi_libpthread_path', 'libpthread.so.0'),
		'/usr/lib/libpthread.dylib',
		'libpthread.so',
	]
	'libffi':     [
		$d('ffi_libffi_path', '/usr/lib/libffi.so.8'),
		'/usr/lib/libffi.so',
		'/usr/lib/libffi.dylib',
		'libffi.so.8',
		'libffi-8.dll',
		'${@VMODROOT}/libffi.so',
	]
	'libsqlite3': [
		$d('ffi_libsqlite3_path', '/usr/lib/libsqlite3.so.0'),
		'/usr/lib/libsqlite3.so',
		'/usr/lib/x86_64-linux-gnu/libsqlite3.so.0',
		'/usr/lib/libsqlite3.dylib',
		'libsqlite3.so.0',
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

// FFIStructTypeDesc represents a cached libffi aggregate type descriptor and its NULL-terminated elements array.
// NOTE: Both must outlive any ffi.prep_cif / ffi.call that uses this type.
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
	ret_ffi_type &ffi.Type = unsafe { nil } // return struct descriptor (set by rtype_for)
	ret_dest     u64 // where an aggregate return is written, given by the caller
	args         []bc.Value
}

// c_ffi_max_args is the number of `&Prim` param slots per FFI call.
const c_ffi_max_args = 16

// CCallback represents a libffi closure calling a W closure `callee` (see `FFI.c_callback`).
struct CCallback {
mut:
	vm      &VM = unsafe { nil }
	callee  bc.Value
	sig     string // `bc.OpCode.c_callback` signature
	cif     ffi.Cif
	atypes  []voidptr
	closure voidptr // `ffi_closure_alloc` result
	code    voidptr // address handed to C
}

pub struct FFI {
mut:
	callbacks         map[u64]&CCallback // closure address -> C callback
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
	for _, cb in f.callbacks {
		ffi.closure_free(cb.closure)
	}
	f.callbacks.clear()
	for _, mut ffi_dyn_lib in f.system_libs {
		ffi_dyn_lib.loader.unregister()
	}
	for _, mut ffi_dyn_lib in f.user_libs {
		ffi_dyn_lib.loader.unregister()
	}
}

// user_lib_paths returns a list of paths to places `<lib>` in `$library <lib>` could be found.
fn user_lib_paths(lib string) []string {
	if os.is_abs_path(lib) {
		return [lib]
	}
	base := os.base(lib)
	return [os.abs_path(lib), os.join_path('${@VMODROOT}', base), base]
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
		dyn_lib.loader = &loader.DynamicLibLoader{
			key:   lib
			paths: user_lib_paths(lib)
		}
		f.user_libs[lib] = dyn_lib
	}
}

fn (mut f FFI) resolve_sym(ffi_sym bc.FFISymbol) !voidptr {
	ffi_lib := ffi_sym.foreign.type as types.FFILib
	return f.resolve_lib_sym(ffi_lib, ffi_sym.foreign.symbol)
}

// resolve_var_sym returns the address of the `$foreign` variable `ffi_sym`.
fn (mut f FFI) resolve_var_sym(ffi_sym bc.FFISymbol) !voidptr {
	$if linux {
		// `RTLD_DEFAULT` is `NULL` on glibc/musl
		addr := C.dlsym(unsafe { nil }, &char(ffi_sym.foreign.symbol.str))
		if !isnil(addr) {
			return addr
		}
	}
	return f.resolve_sym(ffi_sym)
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
	mut sym_err := ''
	mut ff_sym := dl_loader.get_sym(sym_name) or {
		sym_err = err.msg()
		unsafe { nil }
	}
	$if windows {
		if isnil(ff_sym) {
			// the Windows C runtime exports the POSIX names with a leading `_` (`_write`)
			ff_sym = dl_loader.get_sym('_${sym_name}') or { unsafe { nil } }
		}
	}
	if isnil(ff_sym) && sym_err != '' {
		diag := ffi_lib_debug_info(dl_loader.key, dl_loader.paths, sym_name)
		return error('(${@FILE_LINE}) FFI loader could not resolve symbol "${sym_name}" from ${dl_loader.key}: ${sym_err}.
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

// primitive_c_size returns the C-ABI byte size for a W primitive kind, or `none` if `prim` is
// not a primitive stored in native layout. The VM runs on the host, so the host layout applies.
fn primitive_c_size(prim w.Type) ?int {
	if prim !in w.c_typed_primitives {
		return none
	}
	return target.host().prim_size(prim)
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
		.u64 {
			ffi.type_u64_ref
		}
		.usize {
			if sizeof(voidptr) == 4 {
				ffi.type_u32_ref
			} else {
				ffi.type_u64_ref
			}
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
		.isize {
			if sizeof(voidptr) == 4 {
				ffi.type_i32_ref
			} else {
				ffi.type_i64_ref
			}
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

fn (mut f FFI) rtype_for(ffi_fn bc.FFISymbol, mut ctx FFICallCtx) !&ffi.Type {
	fn_rt_type := ffi_fn.fn_type().return_type.get() or { return ffi.type_void_ref }
	if fn_rt_type.is_ref() {
		return ffi.type_pointer_ref
	}
	if fn_rt_type is types.Struct {
		desc := f.struct_ffi_desc(fn_rt_type)!
		ctx.ret_ffi_type = desc.ffi_type
		return desc.ffi_type
	}
	return primitive_ffi_type_ref(fn_rt_type as types.Primitive)!
}

fn invoke(ffi_fn bc.FFISymbol, cif &ffi.Cif, ff_sym voidptr, ff_values_ptr voidptr, mut ctx FFICallCtx) !bc.Value {
	mut memory := unsafe { ctx.memory }
	fn_rt_type := ffi_fn.fn_type().return_type.get() or {
		ffi.call(cif, ff_sym, unsafe { nil }, ff_values_ptr)
		return bc.c_nil_value
	}

	if fn_rt_type.is_ref() {
		mut result := unsafe { nil }
		ffi.call(cif, ff_sym, &result, ff_values_ptr)
		return bc.Value.pointer(u64(result), memory.rt_types.register_type(fn_rt_type))
	}
	if fn_rt_type is types.Struct {
		ffi_t := ctx.ret_ffi_type
		if isnil(ffi_t) {
			panic('(${@FILE_LINE}) FFI function "${ffi_fn.name}": struct return type descriptor not set in ctx - this is a bug')
		}
		// The returned bytes are C-ABI which is also how W's VM stores the value
		tid := memory.rt_types.register_type(fn_rt_type)
		dest := if ctx.ret_dest != 0 {
			ctx.ret_dest
		} else {
			u64(memory.alloc(int(memory.rt_types.size_of(tid))))
		}
		ffi.call(cif, ff_sym, voidptr(dest), ff_values_ptr)
		return bc.Value.aggregate(dest, tid)
	}

	// libffi (integer/bool/?) returns are always a full (u64) register.
	fn_rt := fn_rt_type as types.Primitive
	primitive_c_size(fn_rt.type) or {
		return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" return type "${fn_rt}" not implemented (or supported): ${err.msg()}')
	}
	mut result := u64(0)
	ffi.call(cif, ff_sym, &result, ff_values_ptr)
	return bc.read_native_primitive(&result, fn_rt.type)
}

fn (mut f FFI) gen_ffi_arg(ffi_fn bc.FFISymbol, args []bc.Value, offset int, ff_types &&ffi.Type, val_store &u64, ff_values &voidptr, mut ctx FFICallCtx) ! {
	param := ffi_fn.fn_type().params[offset]
	arg := args[offset]

	if param.type.is_ref() {
		unsafe {
			ff_types[offset] = ffi.type_pointer_ref
			val_store[offset] = arg.addr()
		}
		return
	}

	if param.type is types.Struct {
		if arg.type != .agg {
			return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" arg "${param.ident}": expected a W struct value for a struct-by-value parameter, got ${arg.type_name()}')
		}
		desc := f.struct_ffi_desc(param.type)!
		unsafe {
			ff_types[offset] = desc.ffi_type
			ff_values[offset] = voidptr(arg.addr())
		}
		return
	}

	arg_t := param.type as types.Primitive
	primitive_c_size(arg_t.type) or {
		return error('(${@FILE_LINE}) FFI function "${ffi_fn.name}" argument "${param.ident}" type "${arg_t.ident()}" not implemented (or supported): ${err.msg()}')
	}
	unsafe {
		bc.write_native_primitive(&val_store[offset], arg_t.type, arg)
		ff_types[offset] = primitive_ffi_type_ref(arg_t)!
	}
}

fn unsupported_ffi_var_type(ffi_sym bc.FFISymbol) IError {
	return error('(${@FILE_LINE}) FFI variable "${ffi_sym.name}": only pointer, primitive and C value types are supported, got "${ffi_sym.type.ident()}"')
}

fn is_ffi_var_c_value(type types.Type) bool {
	unwrapped := type.unwrap_alias()
	return unwrapped is types.Struct || unwrapped is types.Union || unwrapped is types.FixedArray
		|| unwrapped is types.Enum || unwrapped is types.Rune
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

// read_var returns the value of the `$foreign` variable `ffi_sym`.
pub fn (mut f FFI) read_var(m &Memory, ffi_sym bc.FFISymbol) !bc.Value {
	mut memory := unsafe { m }
	if ffi_sym.foreign.is_getter {
		addr := f.resolve_getter_addr(ffi_sym)!
		if ffi_sym.type is types.Primitive {
			return bc.read_native_primitive(addr, (ffi_sym.type as types.Primitive).type)
		}
		return error('(${@FILE_LINE}) FFI getter variable "${ffi_sym.name}": only primitive value types are supported, got "${ffi_sym.type.ident()}"')
	}
	addr := f.resolve_var_sym(ffi_sym)!
	if ffi_sym.type.is_ref() {
		return bc.Value.pointer(bc.read_native_ptr(addr), memory.rt_types.register_type(ffi_sym.type))
	}
	if ffi_sym.type is types.Primitive {
		return bc.read_native_primitive(addr, (ffi_sym.type as types.Primitive).type)
	}
	if is_ffi_var_c_value(ffi_sym.type) {
		return memory.load_value(u64(addr), memory.rt_types.register_type(ffi_sym.type))
	}
	return unsupported_ffi_var_type(ffi_sym)
}

// write_var writes `val` to the `$foreign` variable `ffi_sym`.
pub fn (mut f FFI) write_var(m &Memory, ffi_sym bc.FFISymbol, val bc.Value) ! {
	mut memory := unsafe { m }
	if ffi_sym.foreign.is_getter {
		addr := f.resolve_getter_addr(ffi_sym)!
		if ffi_sym.type is types.Primitive {
			bc.write_native_primitive(addr, (ffi_sym.type as types.Primitive).type, val)
			return
		}
		return error('(${@FILE_LINE}) FFI getter variable "${ffi_sym.name}": only primitive value types are supported, got "${ffi_sym.type.ident()}"')
	}
	addr := f.resolve_var_sym(ffi_sym)!
	if ffi_sym.type.is_ref() {
		if val.type !in [.ptr, .agg, .nil] {
			return error('(${@FILE_LINE}) FFI variable "${ffi_sym.name}": expected pointer or nil for write, got ${val.type_name()}')
		}
		bc.write_native_ptr(addr, val.addr())
		return
	}
	if ffi_sym.type is types.Primitive {
		bc.write_native_primitive(addr, (ffi_sym.type as types.Primitive).type, val)
		return
	}
	if is_ffi_var_c_value(ffi_sym.type) {
		type_id := memory.rt_types.register_type(ffi_sym.type)
		if memory.rt_types.get(type_id).kind.is_aggregate() && val.type !in [.agg, .nil] {
			return error('(${@FILE_LINE}) FFI variable "${ffi_sym.name}": expected an aggregate value of "${ffi_sym.type.ident()}" for write, got ${val.type_name()}')
		}
		memory.store_value(u64(addr), type_id, val)
		return
	}
	return unsupported_ffi_var_type(ffi_sym)
}

// call invokes `ffi_fn` and write aggregate return value to `ret_dest`.
pub fn (mut f FFI) call(memory &Memory, ffi_fn bc.FFISymbol, args []bc.Value, ret_dest u64) !bc.Value {
	if intercepted := f.intercept_libc_dl(memory, ffi_fn) {
		return intercepted
	}
	ff_sym := f.resolve_sym(ffi_fn)!
	fn_type := ffi_fn.fn_type()
	ff_nargs := u32(fn_type.params.len)
	assert ff_nargs == args.len

	mut ctx := FFICallCtx{
		memory:   memory
		ret_dest: ret_dest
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
	mut memory := unsafe { m }
	if f.last_dl_error == '' || f.last_dl_error_read {
		return bc.Value.pointer(0, memory.u8_ptr_type_id())
	}
	f.last_dl_error_read = true
	return bc.Value.pointer(u64(f.last_dl_error.str), memory.u8_ptr_type_id())
}

// c_callback_ffi_type returns the libffi type of `c_callback` signature `b`.
fn c_callback_ffi_type(b u8) !&ffi.Type {
	if b == bc.c_callback_ptr {
		return ffi.type_pointer_ref
	}
	t := unsafe { w.Type(b) }
	if t == .void {
		return ffi.type_void_ref
	}
	return primitive_ffi_type_ref(types.Primitive{ type: t })!
}

// c_callback returns a C fn pointer calling the W closure `callee` with C signature `sig` on `vm`.
// NOTE: C fn pointer is only valid as long as `vm` is.
pub fn (mut f FFI) c_callback(vm &VM, callee bc.Value, sig string) !voidptr {
	if callee.type != .closure {
		return error('(${@FILE_LINE}) expected a closure, got ${callee.debug()}')
	}
	key := callee.addr()
	if cb := f.callbacks[key] {
		return cb.code
	}
	mut cb := &CCallback{
		vm:     unsafe { vm }
		callee: callee
		sig:    sig
		atypes: []voidptr{len: sig.len - 1, init: unsafe { nil }}
	}
	for i in 1 .. sig.len {
		cb.atypes[i - 1] = voidptr(c_callback_ffi_type(sig[i])!)
	}
	rtype := c_callback_ffi_type(sig[0])!
	if ffi.prep_cif(&cb.cif, ffi.c_default_abi, u32(cb.atypes.len), rtype, cb.atypes.data) != .ok {
		return error('(${@FILE_LINE}) preparing the C callback interface failed')
	}
	cb.closure = ffi.closure_alloc(sizeof(ffi.Closure), &cb.code)
	if isnil(cb.closure) {
		return error('(${@FILE_LINE}) allocating a C callback failed')
	}
	if ffi.prep_closure_loc(unsafe { &ffi.Closure(cb.closure) }, &cb.cif, voidptr(c_callback_handler),
		cb, cb.code) != .ok {
		ffi.closure_free(cb.closure)
		return error('(${@FILE_LINE}) preparing the C callback failed')
	}
	f.callbacks[key] = cb
	return cb.code
}

// c_callback_handler runs W closure in `CCallback` `user_data` (on the VM is was created for).
// Technically it is then called by C via libffi.
fn c_callback_handler(cif &ffi.Cif, ret voidptr, args &voidptr, user_data voidptr) {
	cb := unsafe { &CCallback(user_data) }
	mut v := cb.vm
	memory := v.memory()
	v.stack_push(cb.callee)
	for i in 1 .. cb.sig.len {
		arg := unsafe { args[i - 1] }
		value := if cb.sig[i] == bc.c_callback_ptr {
			bc.Value.pointer(bc.read_native_ptr(arg), memory.ptr_type_id(.void))
		} else {
			bc.read_native_primitive(arg, unsafe { w.Type(cb.sig[i]) })
		}
		v.stack_push(value)
	}
	res := v.call_value(cb.callee, cb.sig.len - 1, 0) or {
		v.runtime_error('(${@FILE_LINE}) error calling C callback: ${err.msg()}')
		Result.runtime_error
	}
	result := v.stack_pop()
	if res == .runtime_error {
		for e in v.errors {
			eprintln(e.text)
		}
		exit(1)
	}
	if cb.sig[0] == bc.c_callback_ptr {
		bc.write_native_ptr(ret, result.addr())
		return
	}
	t := unsafe { w.Type(cb.sig[0]) }
	unsafe {
		match t {
			.void {}
			.f32, .f64 { bc.write_native_primitive(ret, t, result) }
			.i8, .i16, .i32, .int, .i64, .isize { *(&i64(ret)) = bc.numeric_to_i64(result) }
			.bool { *(&u64(ret)) = if result.as_bool() { u64(1) } else { u64(0) } }
			else { *(&u64(ret)) = bc.numeric_to_u64(result) }
		}
	}
}
