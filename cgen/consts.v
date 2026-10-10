// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cgen

import w

const c_ty_void = 'void'
const c_ty_bool = 'bool'
const c_ty_char = 'char'
const c_ty_i8 = 'int8_t'
const c_ty_i16 = 'int16_t'
const c_ty_i32 = 'int32_t'
const c_ty_i64 = 'int64_t'
const c_ty_isize = 'intptr_t'
const c_ty_u8 = 'uint8_t'
const c_ty_u16 = 'uint16_t'
const c_ty_u32 = 'uint32_t'
const c_ty_u64 = 'uint64_t'
const c_ty_usize = 'uintptr_t'
const c_ty_f32 = 'float'
const c_ty_f64 = 'double'

const c_kw_struct = 'struct'
const c_kw_union = 'union'

const c_ty_string = 'w_string'
const c_ty_array = 'w_array'
const c_ty_map = 'w_map'
const c_ty_context = 'w_context'

const c_prefix_type = 'w_' // user/builtin types
const c_prefix_fn = 'wf_' // functions / methods
const c_prefix_var = 'wv_' // variables / parameters
const c_prefix_global = 'wg_' // globals

const c_ctx_var = '__w_ctx' // `w_context*`
const c_ctx_in_var = '__w_ctx_in' // "incoming"" `context`
const c_ctx_own_var = '__w_ctx_own' // "owned" stack `w_context`
const c_callback_prefix = '__w_cb_' // C ABI "trampoline" W fns passed to C

// `w_res_*` option/result struct fields and `__state` values
const c_res_state = '__state'
const c_res_err = '__err'
const c_res_val = '__val'
const c_res_state_ok = 0
const c_res_state_err = 1
const c_res_state_none = 2

const c_width_ops = ['+', '-', '*', '/', '%', '&', '|', '^', '<<', '>>', '>>>']!

const c_narrow_primitives = [w.Type.i8, .u8, .i16, .u16]!
