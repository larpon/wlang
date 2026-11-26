// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// JNI fns are fn pointers in the `JNIEnv` and `JavaVM` tables, use `FnX_yz(fn_at(env, index))(env, ...)` to call.
// The letter after `Fn` is *return type*, letters after `_` are *parameter types* after first `&void`
// (`JNIEnv*`, `JavaVM*` or the first pointer of `JNI_CreateJavaVM`). `p` is a pointer, `i` a `jint`, `l` a `jlong`, `f` a
// `jfloat`, `d` a `jdouble`, `z` a `jboolean`, `b` a `jbyte`, `c` a `jchar`, `s` a `jshort` and `v` is `void`.

@[c_abi]
alias FnP_ppp = fn (e &void, a &void, b &void, c &void) &void

@[c_abi]
alias FnI_ppp = fn (e &void, a &void, b &void, c &void) i32

@[c_abi]
alias FnL_ppp = fn (e &void, a &void, b &void, c &void) i64

@[c_abi]
alias FnF_ppp = fn (e &void, a &void, b &void, c &void) f32

@[c_abi]
alias FnD_ppp = fn (e &void, a &void, b &void, c &void) f64

@[c_abi]
alias FnZ_ppp = fn (e &void, a &void, b &void, c &void) u8

@[c_abi]
alias FnB_ppp = fn (e &void, a &void, b &void, c &void) i8

@[c_abi]
alias FnC_ppp = fn (e &void, a &void, b &void, c &void) u16

@[c_abi]
alias FnS_ppp = fn (e &void, a &void, b &void, c &void) i16

@[c_abi]
alias FnV_ppp = fn (e &void, a &void, b &void, c &void)

@[c_abi]
alias FnI_ = fn (e &void) i32

@[c_abi]
alias FnP_ = fn (e &void) &void

@[c_abi]
alias FnV_ = fn (e &void)

@[c_abi]
alias FnZ_ = fn (e &void) u8

@[c_abi]
alias FnP_p = fn (e &void, a &void) &void

@[c_abi]
alias FnV_p = fn (e &void, a &void)

@[c_abi]
alias FnI_p = fn (e &void, a &void) i32

@[c_abi]
alias FnL_p = fn (e &void, a &void) i64

@[c_abi]
alias FnI_i = fn (e &void, a i32) i32

@[c_abi]
alias FnP_i = fn (e &void, a i32) &void

@[c_abi]
alias FnP_pp = fn (e &void, a &void, b &void) &void

@[c_abi]
alias FnI_pp = fn (e &void, a &void, b &void) i32

@[c_abi]
alias FnL_pp = fn (e &void, a &void, b &void) i64

@[c_abi]
alias FnZ_pp = fn (e &void, a &void, b &void) u8

@[c_abi]
alias FnP_pi = fn (e &void, a &void, b i32) &void

@[c_abi]
alias FnI_pi = fn (e &void, a &void, b i32) i32

@[c_abi]
alias FnP_pl = fn (e &void, a &void, b i64) &void

@[c_abi]
alias FnV_ppi = fn (e &void, a &void, b &void, c i32)

@[c_abi]
alias FnI_ppi = fn (e &void, a &void, b &void, c i32) i32

@[c_abi]
alias FnP_ipp = fn (e &void, a i32, b &void, c &void) &void

@[c_abi]
alias FnV_pip = fn (e &void, a &void, b i32, c &void)

@[c_abi]
alias FnV_piip = fn (e &void, a &void, b i32, c i32, d &void)

// fn_at returns fn pointer `index` of JNI fn table `table_owner` (a `JNIEnv*` or `JavaVM*`).
@[inline]
fn fn_at(table_owner &void, index int) &void {
	table := $to.<&usize>(table_owner)
	return &void(table[index])
}
