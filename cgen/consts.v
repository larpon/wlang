// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cgen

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
const c_prefix_var = 'wv_' // variables / parameters / globals

const c_ctx_global = 'w_g_context'
