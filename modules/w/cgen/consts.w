// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w.types

c_ty_void :: 'void'
c_ty_bool :: 'bool'
c_ty_char :: 'char'
c_ty_i8 :: 'int8_t'
c_ty_i16 :: 'int16_t'
c_ty_i32 :: 'int32_t'
c_ty_i64 :: 'int64_t'
c_ty_isize :: 'intptr_t'
c_ty_u8 :: 'uint8_t'
c_ty_u16 :: 'uint16_t'
c_ty_u32 :: 'uint32_t'
c_ty_u64 :: 'uint64_t'
c_ty_usize :: 'uintptr_t'
c_ty_f32 :: 'float'
c_ty_f64 :: 'double'

c_kw_struct :: 'struct'
c_kw_inline :: 'inline'

// c_noreturn is the C macro marking a `@[noreturn]` fn, defined by `c_noreturn_c`
c_noreturn :: 'W_NORETURN'
c_noreturn_c :: '#if defined(__STDC_VERSION__) && __STDC_VERSION__ >= 201112L
#define W_NORETURN _Noreturn
#elif defined(__GNUC__) || defined(__TINYC__)
#define W_NORETURN __attribute__((noreturn))
#elif defined(_MSC_VER)
#define W_NORETURN __declspec(noreturn)
#else
#define W_NORETURN
#endif'

// c_asm_sym is the C macro making assembler name string of C symbol name string, defined by `c_asm_sym_c`
c_asm_sym :: 'W_ASM_SYM'
c_asm_sym_c :: '#if defined(__USER_LABEL_PREFIX__)
#define W_ASM_PREFIX __USER_LABEL_PREFIX__
#elif defined(__APPLE__)
#define W_ASM_PREFIX _
#else
#define W_ASM_PREFIX
#endif
#define W_ASM_STR_(x) #x
#define W_ASM_STR(x) W_ASM_STR_(x)
#define W_ASM_SYM(s) W_ASM_STR(W_ASM_PREFIX) s'
c_kw_union :: 'union'

c_ty_string :: 'w_string'
c_ty_array :: 'w_array'
c_ty_map :: 'w_map'
c_ty_context :: 'w_context'

c_prefix_type :: 'w_' // user/builtin types
c_prefix_fn :: 'wf_' // functions / methods
c_prefix_var :: 'wv_' // variables / parameters
c_prefix_global :: 'wg_' // globals

c_ctx_var :: '__w_ctx' // `w_context*`
c_ctx_in_var :: '__w_ctx_in' // "incoming"" `context`
c_ctx_own_var :: '__w_ctx_own' // "owned" stack `w_context`
c_callback_prefix :: '__w_cb_' // C ABI "trampoline" W fns passed to C
c_export_attr :: 'W_EXPORT' // C attributes of `@[export]` fns
c_export_context_init_fn :: '__w_export_context_init' // sets the `context` of `@[export]` fns
c_init_fn :: '__w_init' // run (global) initializers of a `-shared` library
c_init_globals_fn :: '__w_init_globals' // global initializers of `-shared` library
c_init_state_var :: '__w_init_state' // progress of `__w_init`
c_main_entry_fn :: '__w_main' // run `main` of `-shared` library

// `w_res_*` option/result struct fields and `__state` values
c_res_state :: '__state'
c_res_err :: '__err'
c_res_val :: '__val'
c_res_state_ok :: 0
c_res_state_err :: 1
c_res_state_none :: 2

c_width_ops :: [11]string{'+', '-', '*', '/', '%', '&', '|', '^', '<<', '>>', '>>>'}

c_narrow_primitives :: [4]types.Prim{.i8, .u8, .i16, .u16}
