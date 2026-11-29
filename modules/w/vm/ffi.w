// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import ffi
$import dl
$import os
$import w.types
$import w.bytecode
$import encoding.binary
$import mem
$import w.exe

// FFIStructTypeDesc represents a cached libffi aggregate type descriptor and its NULL-terminated elements array.
// NOTE: Both must outlive any ffi.prep_cif / ffi.call that uses this type.
struct FFIStructTypeDesc {
	ffi_type &void = nil // pointer into a heap allocated C.ffi_type
	elements &void = nil // NULL-terminated array of field ffi_type pointers
}

// c_ffi_max_args is the number of `&Prim` param slots per FFI call.
c_ffi_max_args :: 16

// CCallback represents a libffi closure calling a W closure `callee` (see `FFI.c_callback`).
struct CCallback {
	vm      &VM = nil
	callee  bytecode.Value
	sig     string // `bytecode.OpCode.c_callback` signature
	cif     [64]u8 // `ffi.c_cif_size`
	atypes  [16]usize // `c_ffi_max_args` C `ffi_type *`s
	closure &void = nil // `ffi.closure_alloc` result
	code    &void = nil // address handed to C
}

pub struct FFI {
	callbacks          #[u64]u64 // closure address -> `&CCallback`
	system_libs        #[string]u64
	user_libs          #[string]u64
	struct_type_cache  #[string]FFIStructTypeDesc
	user_lib_resolver  FFIUserLibResolver = nil // Resolve a dynamic library through this, if all else fails
	// Workaround guest `dlerror` (native W code using `dl`/`-ldl` *in the VM*)
	last_dl_error      string
	last_dl_error_read bool
	allocator          mem.Allocator
}

pub fn (f &FFI) shutdown() {
	for _, cbp in f.callbacks {
		cb := &CCallback(&void(usize(cbp)))
		ffi.closure_free(cb.closure)
		f.allocator.free(&void(cb))
	}
	f.callbacks.clear()
	for _, h in f.system_libs {
		dl.close(&void(usize(h)))
	}
	for _, h in f.user_libs {
		dl.close(&void(usize(h)))
	}
}

c_dl_open_issue_msg :: 'could not open dynamic library'

// user_lib_paths returns a list of paths to places `<lib>` in `$library <lib>` could be found.
// Paths are allocated via `allocator`.
pub fn user_lib_paths(lib string, allocator mem.Allocator) []string {
	alloc :: __pick_allocator(allocator, context.@allocator)
	paths := []string{cap: 3, @allocator: alloc}
	if os.is_abs_path(lib) {
		paths << lib.clone(alloc)
		return paths
	}
	wd := os.getwd(alloc)
	root := exe.root(allocator: alloc) or { wd.clone(alloc) }
	defer {
		alloc.free(wd.str)
		alloc.free(root.str)
	}
	base := os.base(lib, alloc)
	paths << os.join_path(wd, lib, alloc)
	root_path :: os.join_path(root, base, alloc)
	if root_path in paths {
		alloc.free(root_path.str)
	} else {
		paths << root_path
	}
	paths << base
	return paths
}

pub fn (f &FFI) ensure_access(ffi_sym &bytecode.FFISymbol) ! {
	f.ensure_lib_access(ffi_sym.foreign)!
}

fn (f &FFI) ensure_lib_access(foreign types.Foreign) ! {
	lib := foreign.lib
	if lib in f.system_libs {
		return
	}
	if lib in f.user_libs {
		return
	}
	if foreign.is_system {
		paths := system_lib_candidates(lib, f.allocator)
		defer {
			for cand in paths {
				f.allocator.free(cand.str)
			}
			paths.free()
		}
		for p in paths {
			h := dl.open(p, dl.c_rtld_lazy)
			if h != nil {
				f.system_libs[lib] = u64(h)
				return
			}
		}
		return error('(${@code.file}:${@code.line}) FFI loader could not load system dynamic library "${lib}"'@error)
	}
	// NOTE: user library opens on *first* symbol lookup (`open_user_lib`)
}

// open_user_lib opens the user library `foreign`, if not opened already.
fn (f &FFI) open_user_lib(foreign types.Foreign) ! {
	lib := foreign.lib
	if lib in f.user_libs {
		return
	}
	paths := user_lib_paths(lib, f.allocator)
	defer {
		for p in paths {
			f.allocator.free(p.str)
		}
		paths.free()
	}
	for p in paths {
		h := dl.open(p, dl.c_rtld_lazy)
		if h != nil {
			f.user_libs[lib] = u64(h)
			return
		}
	}
	f.open_user_lib_via_resolver(foreign, foreign.symbol, paths, c_dl_open_issue_msg)!
}

fn (f &FFI) resolve_sym(ffi_sym &bytecode.FFISymbol) !&void {
	f.ensure_lib_access(ffi_sym.foreign)!
	if !ffi_sym.foreign.is_system {
		f.open_user_lib(ffi_sym.foreign)!
	}
	lib :: ffi_sym.foreign.lib
	handle := if ffi_sym.foreign.is_system {
		f.system_libs[lib]
	} else {
		f.user_libs[lib]
	}
	if handle == 0 {
		return error('(${@code.file}:${@code.line}) FFI symbol "${ffi_sym.foreign.symbol}" not found in dynamic libraries'@error)
	}
	ff_sym := dl.sym(&void(usize(handle)), ffi_sym.foreign.symbol)
	$if @os.windows {
		if ff_sym == nil {
			// the Windows C runtime exports the POSIX names with a leading `_` (`_write`)
			ff_sym = dl.sym(&void(usize(handle)), '_${ffi_sym.foreign.symbol}'@temp)
		}
		if ff_sym == nil && lib != 'libc' {
			for path in system_lib_candidates('libc', f.allocator) {
				libc_handle := dl.open(path, dl.c_rtld_now)
				if libc_handle != nil {
					ff_sym = dl.sym(libc_handle, ffi_sym.foreign.symbol)
					if ff_sym != nil {
						break
					}
				}
			}
		}
	}
	if ff_sym == nil {
		return error('(${@code.file}:${@code.line}) FFI loader could not resolve symbol "${ffi_sym.foreign.symbol}" from ${lib}: ${dl.dlerror(f.allocator)}'@error)
	}
	return ff_sym
}

// resolve_var_sym returns the address of the `$foreign` variable `ffi_sym`.
// NOTE: a variable the host executable also references (`environ`) is copy relocated into the
// executable, libc then reads and writes that copy, not the one `dlsym(<libc handle>, ...)` returns.
fn (f &FFI) resolve_var_sym(ffi_sym &bytecode.FFISymbol) !&void {
	$if @os.linux {
		// `RTLD_DEFAULT` is `NULL` on glibc/musl
		addr :: dl.sym(nil, ffi_sym.foreign.symbol)
		if addr != nil {
			return addr
		}
	}
	return f.resolve_sym(ffi_sym)
}

// primitive_ffi_type_ref returns the libffi Type pointer for a W primitive.
fn (f &FFI) open_user_lib_via_resolver(foreign types.Foreign, sym_name string, original_paths []string, open_err string) ! {
	searched :: original_paths.join("', '", f.allocator)
	defer {
		f.allocator.free(searched.str)
	}
	if f.user_lib_resolver == nil {
		return error('(${@code.file}:${@code.line}) FFI loader could not load "${sym_name}" from ${foreign.lib}: ${open_err}.\nUsually this is because the library could not be found. The following list of locations was searched: [\'${searched}\']'@error)
	}
	alt := f.user_lib_resolver(foreign.lib) or {
		return error('(${@code.file}:${@code.line}) FFI loader could not load "${sym_name}" from ${foreign.lib}: ${open_err}.\nThe user-supplied resolver also failed: ${err.msg()}'@error)
	}
	if alt == '' {
		return error('(${@code.file}:${@code.line}) FFI loader could not load "${sym_name}" from ${foreign.lib}: ${open_err}.\nUsually this is because the library could not be found. The following list of locations was searched: [\'${searched}\']'@error)
	}
	new_paths := original_paths.clone(f.allocator)
	new_paths << alt
	defer {
		new_paths.free()
	}
	h := dl.open(alt, dl.c_rtld_lazy)
	if h == nil {
		new_searched :: new_paths.join("', '", f.allocator)
		defer {
			f.allocator.free(new_searched.str)
		}
		return error('(${@code.file}:${@code.line}) FFI loader could not load "${sym_name}" from ${foreign.lib}: ${c_dl_open_issue_msg}.\nUsually this is because the library could not be found. The following list of locations was searched: [\'${new_searched}\']'@error)
	}
	f.user_libs[foreign.lib] = u64(h)
}

// c_ptr_size is size in bytes of a C pointer.
c_ptr_size :: int($sizeof(&void))

// The libffi types of the pointer sized `isize`/`usize`.
c_ffi_type_isize :: $if @arch.arm32 || @arch.i386 || @arch.wasm32 { 'ffi_type_sint32' } $else { 'ffi_type_sint64' }
c_ffi_type_usize :: $if @arch.arm32 || @arch.i386 || @arch.wasm32 { 'ffi_type_uint32' } $else { 'ffi_type_uint64' }

fn primitive_ffi_type_ref(prim types.Prim) !&void {
	symbol := match prim {
		.f32 { 'ffi_type_float' }
		.f64 { 'ffi_type_double' }
		.int, .i32 { 'ffi_type_sint32' }
		.u32 { 'ffi_type_uint32' }
		.bool, .u8, .char { 'ffi_type_uint8' }
		.u64 { 'ffi_type_uint64' }
		.usize { c_ffi_type_usize }
		.i8 { 'ffi_type_sint8' }
		.u16 { 'ffi_type_uint16' }
		.i16 { 'ffi_type_sint16' }
		.i64 { 'ffi_type_sint64' }
		.isize { c_ffi_type_isize }
		else { '' }
	}
	if symbol == '' {
		return error('(${@code.file}:${@code.line}) primitive type "${prim.str().trim_string_left('.')}" has no libffi type ref'@error)
	}
	t :: ffi.type_ref(symbol)
	if t == nil {
		return error('(${@code.file}:${@code.line}) cannot resolve the libffi type descriptors (is libffi installed?)'@error)
	}
	return t
}

fn field_primitive_type(ts &types.Types, tid types.TypeId) ?types.Prim {
	rec :: ts.get(ts.unwrap_alias(tid))
	if rec.kind == .primitive {
		return rec.data.prim.prim
	}
	if rec.kind == .enum_type {
		return rec.data.en.as_prim
	}
	return none
}

// struct_ffi_desc builds (or retrieves from cache) the libffi `FFIStructTypeDesc` for a W struct.
// TODO: nested struct fields are not yet supported.
fn (f &FFI) struct_ffi_desc(m &Memory, tid types.TypeId) !FFIStructTypeDesc {
	ts := m.rt_types.types_reg
	rec :: ts.get(tid)
	ident :: rec.data.st.ident
	if ident in f.struct_type_cache {
		return f.struct_type_cache[ident]
	}

	// Build a NULL-terminated elements array
	count := 0
	for field in rec.data.st.fields {
		frec := ts.get(ts.unwrap_alias(field.tid))
		if frec.kind == .fixed_array && frec.refs == 0 {
			count += frec.data.fa.len
		} else {
			count++
		}
	}
	elements := &void(m.alloc((count + 1) * c_ptr_size))
	ep := &usize(elements)
	i := 0
	for field in rec.data.st.fields {
		frec :: ts.get(ts.unwrap_alias(field.tid))
		if frec.refs > 0 {
			ep[i] = usize(pointer_ffi_type_ref()!)
			i++
			continue
		}
		if frec.kind == .fixed_array {
			elem_prim := field_primitive_type(ts, frec.data.fa.value_type) or {
				panic('TODO: (${@code.file}:${@code.line}) FFI struct "${ident}" field "${field.ident}": only pointer, primitive, enum and fixed array of primitive fields are supported')
			}
			if frec.data.fa.len < 1 {
				return error('(${@code.file}:${@code.line}) FFI struct "${ident}" field "${field.ident}": a fixed array field needs a length of 1 or more'@error)
			}
			elem_ref := primitive_ffi_type_ref(elem_prim)!
			for _ in 0..frec.data.fa.len {
				ep[i] = usize(elem_ref)
				i++
			}
			continue
		}
		prim := field_primitive_type(ts, field.tid) or {
			panic('TODO: (${@code.file}:${@code.line}) FFI struct "${ident}" field "${field.ident}": only pointer, primitive, enum and fixed array of primitive fields are supported')
		}
		ep[i] = usize(primitive_ffi_type_ref(prim)!)
		i++
	}
	ep[count] = usize(0)

	// C `ffi_type` (`size_t size`, `unsigned short alignment`, `unsigned short type`, `ffi_type **elements`)
	ffi_t := &void(m.alloc(3 * c_ptr_size))
	tp := &u8(ffi_t)
	tw := &usize(ffi_t)
	tw[0] = usize(0)
	binary.write_le_u16_ptr(tp, c_ptr_size, u16(0))
	binary.write_le_u16_ptr(tp, c_ptr_size + 2, u16(c_ffi_type_struct))
	tw[2] = usize(elements)

	desc :: FFIStructTypeDesc{
		ffi_type: ffi_t
		elements: elements
	}
	f.struct_type_cache[ident] = desc
	return desc
}

fn (f &FFI) rtype_for(m &Memory, ffi_fn &bytecode.FFISymbol) !&void {
	ts := m.rt_types.types_reg
	ret := fn_return_tid(ts, ffi_fn)
	if ret == types.c_tid_nothing {
		t :: ffi.type_ref('ffi_type_void')
		if t == nil {
			return error('(${@code.file}:${@code.line}) cannot resolve the libffi type descriptors (is libffi installed?)'@error)
		}
		return t
	}
	if ts.is_ref(ret) {
		return pointer_ffi_type_ref()!
	}
	rrec :: ts.get(ts.unwrap_alias(ret))
	if rrec.kind == .struct_type {
		desc :: f.struct_ffi_desc(m, ts.unwrap_alias(ret))!
		return desc.ffi_type
	}
	if rrec.kind == .enum_type {
		return primitive_ffi_type_ref(rrec.data.en.as_prim)!
	}
	return primitive_ffi_type_ref(rrec.data.prim.prim)!
}

fn (f &FFI) invoke(m &Memory, ffi_fn &bytecode.FFISymbol, cif &void, ff_sym &void, ff_values &void, ret_dest u64) !bytecode.Value {
	ts := m.rt_types.types_reg
	ret := fn_return_tid(ts, ffi_fn)
	if ret == types.c_tid_nothing {
		ffi.call(cif, ff_sym, nil, ff_values)
		return bytecode.c_nil_value
	}

	if ts.is_ref(ret) {
		result := u64(0)
		ffi.call(cif, ff_sym, &result, ff_values)
		return bytecode.pointer_value(result, m.rt_types.register_type(ret))
	}
	rrec :: ts.get(ts.unwrap_alias(ret))
	if rrec.kind == .struct_type {
		// The returned bytes are C-ABI which is also how W's VM stores the value
		tid := m.rt_types.register_type(ret)
		dest := if ret_dest != 0 {
			ret_dest
		} else {
			u64(m.alloc(int(m.rt_types.size_of(tid))))
		}
		ffi.call(cif, ff_sym, &void(dest), ff_values)
		return bytecode.aggregate_value(dest, tid)
	}

	// libffi (integer/bool/?) returns are always a full (u64) register.
	prim := if rrec.kind == .enum_type { rrec.data.en.as_prim } else { rrec.data.prim.prim }
	result := u64(0)
	ffi.call(cif, ff_sym, &result, ff_values)
	return bytecode.read_native_primitive(&result, prim)
}

fn (f &FFI) gen_ffi_arg(m &Memory, ffi_fn &bytecode.FFISymbol, args &[16]bytecode.Value, offset int, ff_types &usize, val_store &u8, ff_values &usize) ! {
	ts := m.rt_types.types_reg
	frec :: ts.get(ffi_fn.type)
	param :: frec.data.fnt.params[offset]
	arg := args[offset]

	if ts.is_ref(param.tid) {
		ff_types[offset] = usize(pointer_ffi_type_ref()!)
		binary.write_le_u64_ptr(val_store, offset * 8, arg.addr())
		return
	}

	prec :: ts.get(ts.unwrap_alias(param.tid))
	if prec.kind == .struct_type {
		if arg.type != .agg {
			return error('(${@code.file}:${@code.line}) FFI function "${ffi_fn.name}" arg "${param.ident}": expected a W struct value for a struct-by-value parameter, got ${arg.type_name()}'@error)
		}
		desc :: f.struct_ffi_desc(m, ts.unwrap_alias(param.tid))!
		ff_types[offset] = usize(desc.ffi_type)
		ff_values[offset] = usize(arg.addr())
		return
	}
	if prec.kind == .string_type && arg.type == .agg {
		ff_types[offset] = usize(pointer_ffi_type_ref()!)
		s :: m.read_string(arg.addr())
		binary.write_le_u64_ptr(val_store, offset * 8, u64(s.str))
		return
	}

	prim := if prec.kind == .enum_type {
		prec.data.en.as_prim
	} else if prec.kind == .primitive {
		prec.data.prim.prim
	} else {
		.unknown
	}
	if prim == .unknown {
		return error('(${@code.file}:${@code.line}) FFI function "${ffi_fn.name}" argument "${param.ident}" type "${ts.ident(param.tid)}" not implemented (or supported)'@error)
	}
	bytecode.write_native_primitive(&void(u64(val_store) + u64(offset * 8)), prim, arg)
	ff_types[offset] = usize(primitive_ffi_type_ref(prim)!)
}

@[inline]
fn is_ffi_var_c_value(ts &types.Types, tid types.TypeId) bool {
	rec :: ts.get(ts.unwrap_alias(tid))
	return rec.kind == .struct_type || rec.kind == .union_type || rec.kind == .fixed_array || rec.kind == .enum_type || rec.kind == .rune_type
}

// NOTE: never cache the returned pointer for thread-local accessors it differs per thread.
// TODO: should there be W syntax to mark them?
fn (f &FFI) resolve_getter_addr(ffi_sym &bytecode.FFISymbol) !&void {
	ff_sym := f.resolve_sym(ffi_sym)!
	cif := [64]u8{}
	prep :: ffi.prep_cif(&cif[0], ffi.c_default_abi, u32(0), pointer_ffi_type_ref()!, nil)
	if prep != ffi.c_ok {
		return error('(${@code.file}:${@code.line}) FFI getter "${ffi_sym.name}" (\$foreign ${ffi_sym.foreign.lib} fn \'${ffi_sym.foreign.symbol}\'): prep_cif returned ${prep}'@error)
	}
	result := u64(0)
	ffi.call(&cif[0], ff_sym, &result, nil)
	if result == 0 {
		return error('(${@code.file}:${@code.line}) FFI getter "${ffi_sym.name}" returned a nil pointer'@error)
	}
	return &void(result)
}

// read_var returns the value of the `$foreign` variable `ffi_sym`.
pub fn (f &FFI) read_var(m &Memory, ffi_sym &bytecode.FFISymbol) !bytecode.Value {
	ts := m.rt_types.types_reg
	rec :: ts.get(ts.unwrap_alias(ffi_sym.type))
	if ffi_sym.foreign.is_getter {
		addr := f.resolve_getter_addr(ffi_sym)!
		if rec.kind == .primitive && !ts.is_ref(ffi_sym.type) {
			return bytecode.read_native_primitive(addr, rec.data.prim.prim)
		}
		return error('(${@code.file}:${@code.line}) FFI getter variable "${ffi_sym.name}": only primitive value types are supported, got "${ts.ident(ffi_sym.type)}"'@error)
	}
	addr := f.resolve_var_sym(ffi_sym)!
	if ts.is_ref(ffi_sym.type) {
		return bytecode.pointer_value(bytecode.read_native_ptr(addr), m.rt_types.register_type(ffi_sym.type))
	}
	if rec.kind == .primitive {
		return bytecode.read_native_primitive(addr, rec.data.prim.prim)
	}
	if is_ffi_var_c_value(ts, ffi_sym.type) {
		return m.load_value(u64(addr), m.rt_types.register_type(ffi_sym.type))
	}
	return error('(${@code.file}:${@code.line}) FFI variable "${ffi_sym.name}": only pointer, primitive and C value types are supported, got "${ts.ident(ffi_sym.type)}"'@error)
}

// write_var writes `val` to the `$foreign` variable `ffi_sym`.
pub fn (f &FFI) write_var(m &Memory, ffi_sym &bytecode.FFISymbol, val bytecode.Value) ! {
	ts := m.rt_types.types_reg
	rec :: ts.get(ts.unwrap_alias(ffi_sym.type))
	if ffi_sym.foreign.is_getter {
		addr := f.resolve_getter_addr(ffi_sym)!
		if rec.kind == .primitive && !ts.is_ref(ffi_sym.type) {
			bytecode.write_native_primitive(addr, rec.data.prim.prim, val)
			return
		}
		return error('(${@code.file}:${@code.line}) FFI getter variable "${ffi_sym.name}": only primitive value types are supported, got "${ts.ident(ffi_sym.type)}"'@error)
	}
	addr := f.resolve_var_sym(ffi_sym)!
	if ts.is_ref(ffi_sym.type) {
		if val.type != .ptr && val.type != .agg && val.type != .nil {
			return error('(${@code.file}:${@code.line}) FFI variable "${ffi_sym.name}": expected pointer or nil for write, got ${val.type_name()}'@error)
		}
		bytecode.write_native_ptr(addr, val.addr())
		return
	}
	if rec.kind == .primitive {
		bytecode.write_native_primitive(addr, rec.data.prim.prim, val)
		return
	}
	if is_ffi_var_c_value(ts, ffi_sym.type) {
		type_id := m.rt_types.register_type(ffi_sym.type)
		if m.rt_types.get(type_id).kind.is_aggregate() && val.type != .agg && val.type != .nil {
			return error('(${@code.file}:${@code.line}) FFI variable "${ffi_sym.name}": expected an aggregate value of "${ts.ident(ffi_sym.type)}" for write, got ${val.type_name()}'@error)
		}
		m.store_value(u64(addr), type_id, val)
		return
	}
	return error('(${@code.file}:${@code.line}) FFI variable "${ffi_sym.name}": only pointer, primitive and C value types are supported, got "${ts.ident(ffi_sym.type)}"'@error)
}

// call invokes `ffi_fn` and write aggregate return value to `ret_dest`.
pub fn (f &FFI) call(m &Memory, ffi_fn &bytecode.FFISymbol, args &[16]bytecode.Value, arg_count int, ret_dest u64) !bytecode.Value {
	if intercepted := f.intercept_libc_dl(m, ffi_fn) {
		return intercepted
	}
	result :: f.call_ptr(m, ffi_fn, f.resolve_sym(ffi_fn)!, args, arg_count, ret_dest)!
	f.note_libc_dl_error(ffi_fn)
	return result
}

// call_ptr calls C fn pointer `ff_sym` with the signature of `ffi_fn` and writes an aggregate return value to
// `ret_dest`.
pub fn (f &FFI) call_ptr(m &Memory, ffi_fn &bytecode.FFISymbol, ff_sym &void, args &[16]bytecode.Value, arg_count int, ret_dest u64) !bytecode.Value {
	ff_rtype := f.rtype_for(m, ffi_fn)!

	if arg_count > c_ffi_max_args {
		return error('(${@code.file}:${@code.line}) FFI function "${ffi_fn.name}" has ${arg_count} arguments which exceeds the compile-time max ${c_ffi_max_args}. Bump `c_ffi_max_args`.'@error)
	}

	// `val_store` slots are 8 bytes for any primitive, `ff_types`/`ff_values` are C pointer arrays
	val_store := [16]u64{}
	ff_types := [16]usize{}
	ff_values := [16]usize{}
	for i in 0..arg_count {
		f.gen_ffi_arg(m, ffi_fn, args, i, &ff_types[0], &u8(&val_store[0]), &ff_values[0])!
		if ff_values[i] == usize(0) {
			ff_values[i] = usize(&val_store[i])
		}
	}

	cif := [64]u8{}
	prep_cif_res := ffi.c_ok
	nfixed := w.c_variadic_fixed_args(ffi_fn.foreign.symbol)
	$if @arch.arm64 && (@os.macos || @os.ios) {
		// Apple's arm64 ABI passes the variadic arguments on the stack
		if nfixed >= 0 && nfixed < arg_count {
			prep_cif_res = ffi.prep_cif_var(&cif[0], ffi.c_default_abi, u32(nfixed), u32(arg_count), ff_rtype, &ff_types[0])
		} else {
			prep_cif_res = ffi.prep_cif(&cif[0], ffi.c_default_abi, u32(arg_count), ff_rtype, &ff_types[0])
		}
	} $else {
		prep_cif_res = ffi.prep_cif(&cif[0], ffi.c_default_abi, u32(arg_count), ff_rtype, &ff_types[0])
	}
	if prep_cif_res != ffi.c_ok {
		panic('the preparation of the call interface for "${ffi_fn.name}" failed at runtime. The `ffi.prep_cif` function returned: ${prep_cif_res}.')
	}
	return f.invoke(m, ffi_fn, &cif[0], ff_sym, &ff_values[0], ret_dest)
}

// note_libc_dl_error saves libc's `dl` diagnostic right after a guest `dlopen`/`dlsym`/`dlclose` call.
fn (f &FFI) note_libc_dl_error(ffi_fn &bytecode.FFISymbol) {
	if !ffi_fn.foreign.is_system || ffi_fn.foreign.lib != 'libc' {
		return
	}
	sym := ffi_fn.foreign.symbol
	if sym != 'dlopen' && sym != 'dlsym' && sym != 'dlclose' {
		return
	}
	f.last_dl_error = dl.dlerror(f.allocator)
	f.last_dl_error_read = false
}

// intercept_libc_dl serves guest `dlerror` calls.
fn (f &FFI) intercept_libc_dl(m &Memory, ffi_fn &bytecode.FFISymbol) ?bytecode.Value {
	if !ffi_fn.foreign.is_system || ffi_fn.foreign.lib != 'libc' {
		return none
	}
	if ffi_fn.foreign.symbol != 'dlerror' {
		return none
	}
	if f.last_dl_error == '' || f.last_dl_error_read {
		return bytecode.pointer_value(u64(0), m.u8_ptr_type_id())
	}
	f.last_dl_error_read = true
	return bytecode.pointer_value(u64(f.last_dl_error.str), m.u8_ptr_type_id())
}

c_ffi_type_struct :: 13

pub fn make_ffi(allocator mem.Allocator, user_lib_resolver FFIUserLibResolver) FFI {
	alloc :: __pick_allocator(allocator, context.@allocator)
	return FFI{
		callbacks:         #[u64]u64{@allocator: alloc}
		system_libs:       #[string]u64{@allocator: alloc}
		user_libs:         #[string]u64{@allocator: alloc}
		struct_type_cache: #[string]FFIStructTypeDesc{@allocator: alloc}
		user_lib_resolver: user_lib_resolver
		allocator:         alloc
	}
}

pub fn system_lib_candidates(lib string, allocator mem.Allocator) []string {
	paths := []string{cap: 6, @allocator: allocator}
	if lib == 'libc' {
		paths << '/usr/lib/libc.so.6'.clone(allocator)
		paths << 'libc.so.6'.clone(allocator)
		paths << 'ucrtbase.dll'.clone(allocator)
		paths << 'msvcrt.dll'.clone(allocator)
	} else if lib == 'libm' {
		paths << '/usr/lib/libm.so'.clone(allocator)
		paths << '/usr/lib/libm.so.6'.clone(allocator)
		paths << 'libm.so.6'.clone(allocator)
		paths << 'ucrtbase.dll'.clone(allocator)
		paths << 'msvcrt.dll'.clone(allocator)
	} else if lib == 'libpthread' {
		paths << 'libpthread.so.0'.clone(allocator)
		paths << '/usr/lib/libpthread.dylib'.clone(allocator)
		paths << 'libpthread.so'.clone(allocator)
	} else if lib == 'libffi' {
		paths << '/usr/lib/libffi.so.8'.clone(allocator)
		paths << '/usr/lib/libffi.so'.clone(allocator)
		paths << 'libffi.so.8'.clone(allocator)
		paths << 'libffi-8.dll'.clone(allocator)
	} else if lib == 'libsqlite3' {
		paths << '/usr/lib/libsqlite3.so.0'.clone(allocator)
		paths << '/usr/lib/libsqlite3.so'.clone(allocator)
		paths << '/usr/lib/x86_64-linux-gnu/libsqlite3.so.0'.clone(allocator)
		paths << 'sqlite3.dll'.clone(allocator)
	} else if lib == 'msvcrt' {
		paths << 'msvcrt.dll'.clone(allocator)
	} else if lib == 'kernel32' {
		paths << 'kernel32.dll'.clone(allocator)
	}
	paths << '${lib}${dl.c_dl_ext}'@(allocator)
	paths << '${lib}${dl.c_dl_ext}.6'@(allocator)
	paths << '${lib}${dl.c_dl_ext}.0'@(allocator)
	paths << '${lib}${dl.c_dl_ext}.8'@(allocator)
	return paths
}

fn pointer_ffi_type_ref() !&void {
	t :: ffi.type_ref('ffi_type_pointer')
	if t == nil {
		return error('(${@code.file}:${@code.line}) cannot resolve the libffi type descriptors (is libffi installed?)'@error)
	}
	return t
}

@[inline]
fn fn_return_tid(ts &types.Types, ffi_fn &bytecode.FFISymbol) types.TypeId {
	ret :: ts.get(ffi_fn.type).data.fnt.return_type
	// a fn type without a return type has a `void` one
	return if ret != types.c_tid_nothing && ts.is_void(ret) { types.c_tid_nothing } else { ret }
}

// c_callback_ffi_type returns libffi type of `c_callback` signature `b`.
fn c_callback_ffi_type(b u8) !&void {
	if b == bytecode.c_callback_ptr {
		return pointer_ffi_type_ref()!
	}
	if b == u8(types.Prim.unknown) {
		t :: ffi.type_ref('ffi_type_void')
		if t == nil {
			return error('(${@code.file}:${@code.line}) cannot resolve the libffi type descriptors (is libffi installed?)'@error)
		}
		return t
	}
	return primitive_ffi_type_ref(types.Prim(b))!
}

// c_callback returns a C fn pointer calling the W closure `callee` with C signature `sig` on `v`.
// NOTE: C fn pointer is only valid as long as `v` is.
pub fn (f &FFI) c_callback(v &VM, callee bytecode.Value, sig string) !&void {
	if callee.type != .closure {
		return error('(${@code.file}:${@code.line}) expected a closure, got ${callee.debug()}'@error)
	}
	if int(sig.len) - 1 > c_ffi_max_args {
		return error('(${@code.file}:${@code.line}) a C callback has ${sig.len - 1} parameters which exceeds the max ${c_ffi_max_args}'@error)
	}
	key := callee.addr()
	if cbp := f.callbacks[key] {
		return (&CCallback(&void(usize(cbp)))).code
	}
	cb := &CCallback{
		vm:         v
		callee:     callee
		sig:        sig
		@allocator: f.allocator
	}
	for i in 1..sig.len {
		cb.atypes[i - 1] = usize(c_callback_ffi_type(sig[i])!)
	}
	rtype := c_callback_ffi_type(sig[0])!
	if ffi.prep_cif(&cb.cif[0], ffi.c_default_abi, u32(sig.len - 1), rtype, &cb.atypes[0]) != ffi.c_ok {
		f.allocator.free(&void(cb))
		return error('(${@code.file}:${@code.line}) preparing the C callback interface failed'@error)
	}
	code := &void(nil)
	cb.closure = ffi.closure_alloc(usize(ffi.c_closure_size), &code)
	if cb.closure == nil {
		f.allocator.free(&void(cb))
		return error('(${@code.file}:${@code.line}) allocating a C callback failed'@error)
	}
	cb.code = code
	if ffi.prep_closure_loc(cb.closure, &cb.cif[0], &void(c_callback_handler), &void(cb), code) != ffi.c_ok {
		ffi.closure_free(cb.closure)
		f.allocator.free(&void(cb))
		return error('(${@code.file}:${@code.line}) preparing the C callback failed'@error)
	}
	f.callbacks[key] = u64(usize(&void(cb)))
	return code
}

// c_callback_handler runs W closure in `CCallback` `user_data` (on the VM is was created for).
// Technically it is then called by C via libffi.
fn c_callback_handler(cif &void, ret &void, args &void, user_data &void) {
	cb :: &CCallback(user_data)
	v := cb.vm
	m := v.memory()
	v.stack_push(cb.callee)
	for i in 1..cb.sig.len {
		arg := &void(usize(bytecode.read_native_ptr(&void(u64(args) + u64(i - 1) * u64(c_ptr_size)))))
		if cb.sig[i] == bytecode.c_callback_ptr {
			v.stack_push(bytecode.pointer_value(bytecode.read_native_ptr(arg), m.ptr_type_id(.unknown)))
		} else {
			v.stack_push(bytecode.read_native_primitive(arg, types.Prim(cb.sig[i])))
		}
	}
	res :: v.call_value(cb.callee, int(cb.sig.len) - 1, 0) or {
		v.runtime_error('(${@code.file}:${@code.line}) error calling C callback: ${err.msg()}'@error)
		RunResult.runtime_error
	}
	result := v.stack_pop()
	if res == .runtime_error {
		for e in v.errors {
			eprintln(e.text)
		}
		exit(1)
	}
	if cb.sig[0] == bytecode.c_callback_ptr {
		bytecode.write_native_ptr(ret, result.addr())
		return
	}

	t := types.Prim(cb.sig[0])
	match t {
		.unknown {}
		.f32, .f64 {
			bytecode.write_native_primitive(ret, t, result)
		}
		.i8, .i16, .i32, .int, .i64, .isize {
			p := &i64(ret)
			*p = result.numeric_to_i64()
		}
		.bool {
			p := &u64(ret)
			*p = if result.as_bool() { u64(1) } else { u64(0) }
		}
		else {
			p := &u64(ret)
			*p = result.numeric_to_u64()
		}
	}
}
