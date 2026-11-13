// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import ffi

c_call_max_args :: 10 // max argument count of `c_call`

// c_call calls C fn `f` with integer and pointer `args` and returns its integer or pointer result. `f` is a `dl.sym`
// pointer. VM and `jit` backends use it for libraries loaded at runtime.
fn c_call(f &void, args ...u64) u64 {
	if args.len > c_call_max_args {
		panic('(${@code.file}:${@code.line}) c_call supports ${c_call_max_args} arguments')
	}
	slots := [c_call_max_args]u64{}
	values := [c_call_max_args]&void{}
	types := [c_call_max_args]&void{}
	u64_type :: ffi.type_ref('ffi_type_uint64')
	for i, a in args {
		slots[i] = a
		values[i] = &void(&slots[i])
		types[i] = u64_type
	}
	cif := [ffi.c_cif_size]u8{}
	if ffi.prep_cif(&cif[0], ffi.c_default_abi, u32(args.len), u64_type, &types[0]) != ffi.c_ok {
		panic('(${@code.file}:${@code.line}) ffi_prep_cif failed')
	}
	result := u64(0)
	ffi.call(&cif[0], f, &result, &values[0])
	return result
}

// c_int returns `c_call` result `r` as a C `int`.
@[inline]
fn c_int(r u64) int {
	return int(i32(u32(r)))
}

// c_arg returns C `int` `x` as a sign extended `c_call` argument.
@[inline]
fn c_arg(x int) u64 {
	return u64(i64(x))
}

// c_ptr returns pointer `p` as a `c_call` argument.
@[inline]
fn c_ptr(p &void) u64 {
	// TODO: VM fails on cast of `nil` pointer to an integer
	return if p == nil { u64(0) } else { u64(p) }
}
