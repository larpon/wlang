// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module w

import os
import strconv

pub const c_global_ident = 'global'
pub const c_scope_qualifier = ':' // Used to denote a module scope (`global.main.f:em` where `em` is a module)
pub const c_builtin_ident = 'builtin'
pub const c_builtin_scope = 'global.builtin'
pub const c_main_fn_ident = 'main'
pub const c_main_fn_scope = 'global.main'
pub const c_main_fn_scope_id = 'global.main.main'
pub const c_ignore_ident = '_'
pub const c_arguments_fn_ident = 'arguments' // builtin fn returning the program's CLI args
pub const c_program_args_define = '__w_args' // `-d` key containing the program's CLI args (`\n` separated)
pub const c_program_args_fn_ident = '__program_args' // builtin fn the CAT sets to return the `__w_args` value
pub const c_target_os_define = '__w_os' // `-d` key containing value of `-os <target>`
pub const c_target_arch_define = '__w_arch' // `-d` key containing value of `-arch <target>`
pub const c_backtrace_define = '__w_backtrace' // `-d` key set by `-backtrace`
pub const c_no_bounds_checking_define = 'no_bounds_checking' // `-d` key set by `-no-bounds-checking`
pub const c_assert_failed_fn = '__assert_failed' // builtin fn handling failed `assert`s (`cat/assert.v`)
pub const c_print_backtrace_fn = 'w_print_backtrace' // C (`cgen`) / VM (intercepted) fn for printing call stack
pub const c_os_linux = 'linux' // `@os.linux`, `-os linux`
pub const c_os_windows = 'windows' // `@os.windows`, `-os windows`
pub const c_os_macos = 'macos' // `@os.macos`, `-os macos`
pub const c_os_freebsd = 'freebsd' // `@os.freebsd`, `-os freebsd`
pub const c_os_openbsd = 'openbsd' // `@os.openbsd`, `-os openbsd`
pub const c_os_android = 'android' // `@os.android`, `-os android`
pub const c_os_wasm32_emcc = 'wasm32_emcc' // `@os.wasm32_emcc`, `-os wasm32_emcc` (Emscripten / `emcc`) ILP32 target
pub const c_arch_amd64 = 'amd64' // `@arch.amd64`, `-arch amd64`
pub const c_arch_arm64 = 'arm64' // `@arch.arm64`, `-arch arm64`
pub const c_arch_arm32 = 'arm32' // `@arch.arm32`, `-arch arm32` ILP32 target
pub const c_arch_i386 = 'i386' // `@arch.i386`, `-arch i386` ILP32 target
pub const c_deferred_struct_type_ident = '<deferred>' // `UnionOrStructInitExpr.type_ident` placeholder
pub const c_builtin_ierror_ident = 'IError' // builtin error struct type for `err` in `or { }` blocks
pub const c_builtin_error_ident = 'error' // builtin `error(msg, code: n)`
pub const c_or_err_ident = 'err' // identifier for error value inside `or { }` blocks
pub const c_defer_returned_ident = '__w_defer_returned' // variable `$returned` is desugared to
pub const c_poly_modify_fn_prefix = '__w_modify_' // temp fn ident prefix for `$modify` comptime block

pub const c_typeinfo_ident = 'TypeInfo' // builtin type introspection struct (`$typeof(T)` value)
pub const c_typeinfo_sub_ident = 'SubTypeInfo' // builtin sub type info struct (the `TypeInfo` fields below)
pub const c_typeinfo_elem_field = 'elem' // `TypeInfo` pointer/array/fixed array element info field
pub const c_typeinfo_key_field = 'key' // `TypeInfo` map key info field
pub const c_typeinfo_value_field = 'value' // `TypeInfo` map value info field

pub const c_typeinfo_kind_primitive = 'primitive'
pub const c_typeinfo_kind_pointer = 'pointer'
pub const c_typeinfo_kind_array = 'array'
pub const c_typeinfo_kind_fixed_array = 'fixed_array'
pub const c_typeinfo_kind_map = 'map'
pub const c_typeinfo_kind_struct = 'struct'
pub const c_typeinfo_kind_union = 'union'
pub const c_typeinfo_kind_enum = 'enum'
pub const c_typeinfo_kind_fn = 'fn'
pub const c_typeinfo_kind_string = 'string'
pub const c_typeinfo_kind_rune = 'rune'
pub const c_typeinfo_kind_void = 'void'

pub enum BuiltinComplexType {
	any
	array
	context
	map
	rune // `rune` is an `alias` to `u32`
	string
	void
}

pub fn (bt BuiltinComplexType) ident() string {
	return match bt {
		.any { 'any' }
		.array { 'array' }
		.context { 'context' }
		.map { 'map' }
		.rune { 'rune' }
		.string { 'string' }
		.void { 'void' }
	}
}

pub enum MemberKind {
	field
	method
}

pub const c_builtin_any_ident = BuiltinComplexType.any.ident()
pub const c_builtin_context_ident = BuiltinComplexType.context.ident()
pub const c_builtin_string_ident = BuiltinComplexType.string.ident()
pub const c_builtin_rune_ident = BuiltinComplexType.rune.ident()
pub const c_builtin_void_ident = BuiltinComplexType.void.ident()
pub const c_builtin_nil_ident = 'nil'
pub const c_builtin_none_ident = 'none'

pub const c_str_method = 'str' // the magic (`x.str(...)`)

pub const c_rune_str_fn = '__utf8_encode_rune' // builtin for converting `rune`/`char` to UTF-8 `string`

pub const c_str_join_fn = '__str_join' // internal string join used for desugaring
pub const c_str_join_and_free_fn = '__str_join_and_free' // internal string join that free CAT temporary / generated parts
pub const c_join_fn = 'join' // public variadic string join (`join(parts ...string, a mem.Allocator)`)

// For builtin string interpolation format specifier (e.g. `${x:5d}`) desugaring
pub const c_fmt_int_fn = '__fmt_int'
pub const c_fmt_uint_fn = '__fmt_uint'
pub const c_fmt_char_fn = '__fmt_char'
pub const c_fmt_str_fn = '__fmt_str'
pub const c_fmt_str_and_free_fn = '__fmt_str_and_free'
pub const c_fmt_f64_fn = '__fmt_f64'
pub const c_fmt_f64_exp_fn = '__fmt_f64_exp'

pub const c_op_method_idents = ['==', '!=', '<', '<=', '>', '>=']! // valid operator ("overload") method names (e.g. `fn (a &Foo) == (b &Foo) bool`)

// c_const_mutating_methods are builtin `array`/`map` methods that modify the receiver
pub const c_const_mutating_methods = ['__push', '__set', 'clear', 'delete', 'delete_many',
	'ensure_cap', 'free', 'insert', 'pop', 'trim']!

pub const c_attr_params = 'params' // `@[params]` attribute on struct/union declarations

pub const c_attr_foreign = 'foreign' // `@[foreign: <lib>]` attribute on struct/union/enum for external C type

pub const c_attr_typedef = 'typedef' // `@[typedef]` struct/union

pub const c_attr_size = 'size' // `@[size: <bytes>]` C size of a `@[foreign]` struct/union

pub const c_attr_align = 'align' // `@[align: <bytes>]` C alignment of a `@[foreign]` struct/union

pub const c_attr_shadow = 'shadow' // `@[shadow]` allows an `alias` method to shadow the aliased type's method

pub const c_attr_w_allocator = 'w_allocator' // `@[w_allocator]` for marking `mem.Allocator` methods (used for VM GC tracking)
pub const c_attr_w_allocator_bootstrap = 'w_allocator_bootstrap' // `@[w_allocator_bootstrap]` prevents heap allocations via `__heap_alloc`/`context.@allocator`

pub const c_mem_module = 'mem' // `mem` module ident

pub const c_cmp_module = 'cmp' // `cmp` module ident

// For `spawn` / `thread` support via the `async` module
pub const c_async_module = 'async' // `async` module ident
pub const c_async_scope_id = '${c_global_ident}.${c_async_module}'
pub const c_sync_module = 'sync' // `async.sync` module ident (`chan T`, `<-`, `select`)
pub const c_sync_import = '${c_async_module}.${c_sync_module}' // `$import async.sync`
pub const c_sync_scope_id = '${c_global_ident}.${c_sync_module}'
pub const c_async_thread_ident = 'Thread' // `async.Thread.<$T>` (type of `spawn <call returning T>`)
pub const c_async_void_thread_ident = 'VoidThread' // `async.VoidThread` (type of `spawn <call returning nothing / void>`)
pub const c_async_thread_handle_field = 'h' // OS thread handle field (on both thread types!)
pub const c_async_thread_result_field = 'ret' // `async.Thread.<$T>`'s `&$T` result field
pub const c_async_thread_start_fn = '__thread_start'
pub const c_async_thread_detach_fn = '__thread_detach'
pub const c_async_yield_fn = 'yield'
pub const c_async_handle_ident = 'Handle'
pub const c_thread_type_ident = 'thread'

// For `chan` / `<-` / `select` support via the `async` module
pub const c_sync_chan_ident = 'Chan' // `sync.Chan.<$T>` (type of `chan T`)
pub const c_sync_channel_ident = 'Channel' // `sync.Channel` (the channel `sync.Chan.<$T>` wraps)
pub const c_sync_direction_ident = 'Direction' // `sync.Direction` (`select` transfer direction)
pub const c_sync_new_chan_fn = '__new_chan' // `chan T{cap: n}`
pub const c_sync_channel_select_fn = 'channel_select' // `select { ... }`
pub const c_chan_channel_field = 'ch' // `sync.Chan.<$T>`'s `&Channel` field
pub const c_chan_cap_field = 'cap' // `chan T{cap: n}` and `ch.cap`
pub const c_chan_len_field = 'len' // `ch.len`
pub const c_chan_closed_field = 'closed' // `ch.closed`
pub const c_chan_len_method = '__len'
pub const c_chan_closed_method = '__closed'
pub const c_chan_cap_method = '__cap'
pub const c_chan_popval_method = '__popval' // `<-ch`
pub const c_chan_option_popval_method = '__option_popval' // `<-ch or { }` / `<-ch!`
pub const c_chan_guard_popval_method = '__guard_popval' // `if x := <-ch { }`
pub const c_chan_pushval_method = '__pushval' // `ch <- x`
pub const c_chan_option_pushval_method = '__option_pushval' // `ch <- x or { }` / `ch <- x!`
pub const c_chan_elem_method = '__elem' // `select` push object
pub const c_chan_zero_elem_method = '__zero_elem' // `select` pop object
pub const c_array_free_method = 'free'
pub const c_select_tmp_prefix = '__select_' // `select` temporaries

pub const c_cmp_eq_fn = 'eq' // `cmp.eq` compare (poly) fn ident

pub const c_cmp_exists_fn = 'exists' // `cmp.exists` array element search (poly) fn ident

pub const c_mem_scope_id = '${c_global_ident}.${c_mem_module}' // scope path `mem` module

// HACK: ... or hack-ish to keep track of temp/error arenas in spawned threads
pub const c_mem_thread_arena_fn = '__thread_arena'
pub const c_mem_thread_arena_end_fn = '__thread_arena_end'

pub const c_allocator_ident = 'Allocator' // `mem.Allocator` struct ident

pub const c_mem_allocator = '${c_mem_module}.${c_allocator_ident}' // `mem.Allocator`

pub const c_at_allocator_key = '@allocator' // `@allocator:` init key of `&T{}`, `[]T{}` and `#[K]V{}` inits

pub const c_spread_init_key = '...' // `T{...src, f: v}` struct init spread

pub const c_allocator_field = c_at_allocator_key // `context.@allocator` field ident
pub const c_temp_allocator_field = 'temp_allocator' // `context.temp_allocator` field ident
pub const c_error_allocator_field = 'error_allocator' // `context.error_allocator` field ident

pub const c_builtin_heap_alloc_fn = '__heap_alloc' // builtin for allocating a type on the heap (`&T{...}`)
pub const c_builtin_fixed_index_fn = '__fixed_index' // builtin checking a fixed array index (`cat/fixed_array.v`)

pub enum MemOp as u8 {
	none
	alloc
	free
	resize
	reset
}

pub fn mem_op_from_ident(ident string) MemOp {
	return match ident {
		'alloc' { .alloc }
		'free' { .free }
		'resize' { .resize }
		'reset' { .reset }
		else { .none }
	}
}

// NOTE: if adding new methods also add to is_builtin_array_or_map_method
pub const c_builtin_array_ident = BuiltinComplexType.array.ident()
pub const c_builtin_array_new_fn = '__new_array'
pub const c_builtin_array_new_init_fn = '__new_array_init'
pub const c_builtin_array_new_init_alloc_fn = '__new_array_init_alloc'
pub const c_builtin_array_method_push = '__push'
pub const c_builtin_array_method_set = '__set'
pub const c_builtin_array_method_pop = 'pop'
pub const c_builtin_array_method_clear = 'clear'
pub const c_builtin_array_method_trim = 'trim'
pub const c_builtin_array_method_clone = 'clone'
pub const c_builtin_array_method_slice_view = 'slice_view'
pub const c_builtin_array_method_slice_clone = 'slice_clone'
pub const c_builtin_array_method_insert = 'insert'
pub const c_builtin_array_method_delete = 'delete'
pub const c_builtin_array_method_delete_many = 'delete_many'
pub const c_builtin_array_method_free = 'free'
pub const c_builtin_array_method_ensure_cap = 'ensure_cap'
pub const c_builtin_array_exists_fn = '__array_exists' // `x in <dynamic array>`

pub const c_array_init_key = 'init'
pub const c_array_cap_field = 'cap'
pub const c_array_len_field = 'len'
pub const c_array_data_field = 'data'
pub const c_array_elem_size_field = 'elem_size'
pub const c_array_elem_type_field = 'elem_type'

// NOTE: if adding new methods also add to is_builtin_array_or_map_method
pub const c_builtin_map_ident = BuiltinComplexType.map.ident()
pub const c_builtin_map_new_fn = '__new_map'
pub const c_builtin_map_new_alloc_fn = '__new_map_alloc'
pub const c_builtin_map_set_fn = '__map_set'
pub const c_builtin_map_get_fn = '__map_get'
pub const c_builtin_map_allocator_fn = '__map_allocator' // `m[k]` default value allocator
pub const c_builtin_map_exists_fn = '__map_exists' // `k in m`
pub const c_builtin_map_delete_fn = '__map_delete' // `m.delete(k)`
pub const c_builtin_map_free_fn = '__map_free' // `m.free()`
pub const c_builtin_map_kv_len_fn = '__map_kv_len' // `for k, v in m` len helper
pub const c_builtin_map_kv_has_index_fn = '__map_kv_has_index' // `for k, v in m`
pub const c_builtin_map_kv_key_fn = '__map_kv_key' // `for k, v in m` key
pub const c_builtin_map_kv_value_fn = '__map_kv_value' // `for k, v in m` value
pub const c_map_method_delete = 'delete' // `m.delete(<key>)`
pub const c_map_method_free = 'free' // `m.free()`
pub const c_map_method_clone = 'clone' // `m.clone()`

// is_builtin_array_or_map_method returns `true` for a builtin `array`/`map` method name
// NOTE: only ones with own desugar / receiver handling
pub fn is_builtin_array_or_map_method(name string) bool {
	return name in [c_builtin_array_method_push, c_builtin_array_method_set,
		c_builtin_array_method_pop, c_builtin_array_method_clear, c_builtin_array_method_trim,
		c_builtin_array_method_clone, c_builtin_array_method_slice_view,
		c_builtin_array_method_slice_clone, c_builtin_array_method_insert,
		c_builtin_array_method_delete, c_builtin_array_method_delete_many,
		c_builtin_array_method_free, c_builtin_array_method_ensure_cap]!
}

// `key_kind` tag values passed to `__new_map` (see "builtin/map.w").
pub const c_map_key_kind_int = 0
pub const c_map_key_kind_string = 1

// `struct string` field names (see "builtin/string.w")
pub const c_string_str_field = 'str'
pub const c_string_len_field = 'len'

// pub const c_builtin_i8_ident = '${Type.i8}'
// pub const c_builtin_i16_ident = '${Type.i16}'
// pub const c_builtin_i32_ident = '${Type.i32}'
pub const c_builtin_int_ident = '${Type.int}'
// pub const c_builtin_i64_ident = '${Type.i64}'
// pub const c_builtin_isize_ident = '${Type.isize}'
// pub const c_builtin_u8_ident = '${Type.u8}'
// pub const c_builtin_u16_ident = '${Type.u16}'
// pub const c_builtin_u32_ident = '${Type.u32}'
// pub const c_builtin_u64_ident = '${Type.u64}'
// pub const c_builtin_usize_ident = '${Type.usize}'
// pub const c_builtin_f32_ident = '${Type.f32}'
pub const c_builtin_f64_ident = '${Type.f64}'
// pub const c_builtin_char_ident = '${Type.char}'
pub const c_builtin_bool_ident = '${Type.bool}'

pub const c_builtin_complex_types = [
	BuiltinComplexType.any.ident(),
	BuiltinComplexType.array.ident(),
	BuiltinComplexType.context.ident(),
	BuiltinComplexType.map.ident(),
	BuiltinComplexType.rune.ident(),
	BuiltinComplexType.string.ident(),
	BuiltinComplexType.void.ident(),
]!

pub const c_program_fn_ident = '<program>'
pub const c_module_fn_ident = '<module>'
pub const c_unused_scope_id = '<:unused:>'
pub const c_max_fn_parameters = 256 - 2 // context, receiver
pub const c_max_closure_captures = 127
pub const c_max_struct_fields = 1023

@[flag]
pub enum Std {
	in
	out
	err
}

@[flag]
pub enum Hints {
	const
	compile_time_const
}

pub enum Type {
	unknown
	void
	i8
	i16
	i32
	int
	i64
	isize
	u8
	u16
	u32
	u64
	usize
	f32
	f64
	char
	bool
	// NOTE: Untyped variants. A literal (e.g. `60` or `1.5`) has an "untyped" type until it is assigned, returned, passed as arg etc.
	// NOTE: untyped_* are considered primitives.
	untyped_bool
	untyped_int
	untyped_rune
	untyped_float
	// none
	string
	array_dynamic
	array_fixed
	map
	// chan
	// any
	struct
	// type
	// multi_return
	// sum_type
	alias
	enum
	function
	ffi_lib // external C library bound via `$system_library` or `$library`
	// interface
	// aggregate
	// thread
	// comment
	_end_ // NOTE: _end_ is a marker/count
}

pub const c_typed_primitives = [Type.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64,
	.usize, .f32, .f64, .char, .bool]!

// c_native_scalar_primitives are the primitive kinds stored in native (C-ABI) layout. Helps with correct byte V/C interop.
// NOTE: the only difference from `c_typed_primitives` and this list is `char`.
// This is due to W's support for:
// * "c :char: `C`" (a `rune` in the type system)
// * Handling of C-ABI layouts/sizes
pub const c_native_scalar_primitives = [Type.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32,
	.u64, .usize, .f32, .f64, .bool]!

// Untyped kinds (all BasicLitExpr) are internal and resolves from context/usage.
pub const c_untyped_primitives = [Type.untyped_bool, .untyped_int, .untyped_rune, .untyped_float]!

pub const c_primitives = [Type.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize,
	.f32, .f64, .char, .bool, .untyped_bool, .untyped_int, .untyped_rune, .untyped_float]!

pub const c_primitive_first_bytes = [u8(`i`), `u`, `f`, `b`, `c`]!

// is_untyped_kind returns `true` if `t` is one of the untyped primitive kinds.
pub fn is_untyped_kind(t Type) bool {
	return match t {
		.untyped_bool, .untyped_int, .untyped_rune, .untyped_float { true }
		else { false }
	}
}

// is_integer_kind returns `true` if `t` is a typed or untyped integer.
pub fn is_integer_kind(t Type) bool {
	return match t {
		.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize, .char, .untyped_int,
		.untyped_rune {
			true
		}
		else {
			false
		}
	}
}

// is_signed_integer returns `true` if `t` is a signed integer type.
pub fn (t Type) is_signed_integer() bool {
	return match t {
		.i8, .i16, .i32, .int, .i64, .isize, .untyped_int { true }
		else { false }
	}
}

// is_unsigned_integer returns `true` if `t` is an unsigned integer type.
pub fn (t Type) is_unsigned_integer() bool {
	return match t {
		.u8, .u16, .u32, .u64, .usize, .char, .untyped_rune { true }
		else { false }
	}
}

// is_float_kind returns `true` if `t` is a typed or untyped float.
pub fn is_float_kind(t Type) bool {
	return match t {
		.f32, .f64, .untyped_float { true }
		else { false }
	}
}

// is_number_kind returns `true` if `t` is a typed or untyped integer or float.
pub fn is_number_kind(t Type) bool {
	return is_integer_kind(t) || is_float_kind(t)
}

// is_bool_kind returns `true` if `t` is a typed or untyped bool.
pub fn is_bool_kind(t Type) bool {
	return t == .bool || t == .untyped_bool
}

pub const c_i8_min = i64(-128)
pub const c_i8_max = i64(127)
pub const c_i16_min = i64(-32768)
pub const c_i16_max = i64(32767)
pub const c_i32_min = i64(-2147483648)
pub const c_i32_max = i64(2147483647)
pub const c_i64_min = i64(-9223372036854775807 - 1) // V's literal parser caps at i64.max
pub const c_i64_max = i64(9223372036854775807)
pub const c_u8_max = u64(255)
pub const c_u16_max = u64(65535)
pub const c_u32_max = u64(4294967295)
pub const c_u64_max = u64(18446744073709551615)

pub enum Keyword as u16 {
	alias
	as
	// asm
	assert
	// atomic
	break
	chan
	const
	continue
	defer
	else
	enum
	true
	false
	fn
	for
	// global
	// go
	// goto
	if
	import
	in
	// interface
	// implements
	// is
	match
	module
	// mut
	nil
	// shared
	// lock
	// rlock
	none
	return
	select
	// like
	// ilike
	// sizeof
	// isreftype
	// likely
	// unlikely
	// offsetof
	struct
	// typeof
	// dump
	or
	union
	pub
	// static
	// volatile
	context
	push_context
	unsafe
	spawn
	_end_ // NOTE: _end_ is a marker/count, not a keyword...
}

pub const print_identifiers = [
	'println',
	'eprintln',
	'print',
	'eprint',
]!

pub enum CompileTimeIdent {
	import         // $import <IdentExpr>
	load           // $load '<StringExpr>' loads + merges a W source file at compile time
	code           // $code '<StringExpr>' parses + merges a W source string at compile time
	run            // $run <CallExpr>()
	if             // $if <expr> { ... } $else $if { ... } $else { ... }
	system_library // $system_library 'libname' declares an FFI library binding
	library        // $library './path/to/lib.so' declares a user-supplied FFI library by path
	foreign        // $foreign <lib_ident> marks a fn as a foreign (C) function
	sizeof         // $sizeof(<TypeIdent>) evaluates to byte size of a type at compile time
	offsetof       // $offsetof(<TypeIdent>.<field>) evaluates to the C-ABI byte offset of a field at compile time
	println        // $println(<expr>) prints expr to stdout at compile time, node is removed
	print          // $print(<expr>) prints expr to stdout (no newline) at compile time, node is removed
	eprintln       // $eprintln(<expr>) prints expr to stderr at compile time, node is removed
	eprint         // $eprint(<expr>) prints expr to stderr (no newline) at compile time, node is removed
	error          // $error('<message>') emits a compile error, node is removed
	c              // $c <lib> { #include ...; $flag .c ...; $flag .ld ... } C backend scope
	flag           // $flag (only valid inside a `$c <lib> { ... }` block)
	returned       // $returned is the fn return value (only valid inside a `defer` block)
	typeof         // $typeof(<T>) evaluates to a `TypeInfo` value at compile time
	for            // $for <ident> in typeof(<T>).fields { ... } compile time loop
	to             // $to.<T>(<ptr>) sugar for `*&T(<ptr>)`
}

pub const c_comptime_foreign_ident = '${CompileTimeIdent.foreign}'

// `$flag .<tag>` inside a `$c <lib> { ... }` block
pub const c_cflag_tag = 'c' // `$flag .c <text>`
pub const c_ldflag_tag = 'ld' // `$flag .ld <text>`

pub const c_keyword_if_ident = '${Keyword.if}'
pub const c_keyword_else_ident = '${Keyword.else}'
pub const c_keyword_struct_ident = '${Keyword.struct}'
pub const c_keyword_union_ident = '${Keyword.union}'
pub const c_keyword_enum_ident = '${Keyword.enum}'
pub const c_keyword_alias_ident = '${Keyword.alias}'
pub const c_keyword_pub_ident = '${Keyword.pub}'
pub const c_pub_decl_prefix = '${Keyword.pub} ' // `pub `

pub enum FFILibType {
	system
	user
	_end_ // NOTE: _end_ is a marker/count
}

pub enum Backend {
	vm // software bytecode VM (default)
	c  // C99 transpiler (cgen)
}

pub const c_supported_backends = ['vm', 'c']!

pub const c_compilation_failed = 'compilation failed:'

pub struct BuildEnv {
pub mut:
	backend Backend
	prod    bool
	defines map[string]string // `-d flag_name` / `-d flag_name=value` compile-time defines
}

pub fn (e &BuildEnv) define(name string) ?string {
	return e.defines[name] or { return none }
}

pub fn (e &BuildEnv) has_define(name string) bool {
	return name in e.defines
}

pub fn (e &BuildEnv) target_os() string {
	return e.defines[c_target_os_define] or { '' }
}

pub fn (e &BuildEnv) target_arch() string {
	return e.defines[c_target_arch_define] or { '' }
}

pub type InputId = u16

pub struct Input {
pub:
	source    string // file path or source code
	buffer_u8 []u8   // u8 array source code
	type      InputType
}

pub fn (mut i Input) free() {
	unsafe {
		// i.source.free()
		i.buffer_u8.free()
	}
}

pub fn (i &Input) to(input_type InputType) !Input {
	match input_type {
		.buffer_u8 {
			match i.type {
				.code {
					return Input{
						source:    i.source // <memory> ??
						buffer_u8: i.source.bytes()
						type:      .buffer_u8
					}
				}
				.file {
					return Input{
						source:    i.source
						buffer_u8: os.read_bytes(i.source) or {
							return error('could not read input file "${i.source}"')
						}
						type:      .buffer_u8
					}
				}
				.buffer_u8 {
					return Input{
						...i
					}
				}
			}
		}
		else {
			return error('unsupported input conversion from "${i.type}" to "${input_type}"')
		}
	}
}

pub fn (i &Input) trace() string {
	match i.type {
		.code {
			return '${i.type}: ${i.source#[..50].replace_each(['\n', ' ', '\r', '', '\t', ' '])}'
		}
		.file {
			return '${i.type}: ${i.source}'
		}
		.buffer_u8 {
			return '${i.type}: ${i.buffer_u8#[..50].bytestr().replace_each(['\n', ' ', '\r', '',
				'\t', ' '])}'
		}
	}
}

pub fn (i &Input) dump() {
	match i.type {
		.code {
			eprintln('${i.type}:')
			eprintln(i.source)
		}
		.file {
			eprintln('${i.type}: ${i.source}:')
			eprintln(os.read_file(i.source) or {
				panic('Input.dump() could not read input file "${i.source}"')
			})
		}
		.buffer_u8 {
			eprintln('${i.type}:')
			eprintln(i.source)
		}
	}
}

pub enum InputType {
	code
	buffer_u8
	file
}

pub enum Stage as u8 {
	compile_time
	run_time
}

pub struct Trace {
pub:
	stage Stage
	level u16
}

pub fn (t Trace) indent(str string) string {
	return str.repeat(t.level)
}

pub fn (wt Trace) bump_level() Trace {
	return Trace{
		stage: wt.stage
		level: wt.level + 1
	}
}

pub fn (wt Trace) unbump_level() Trace {
	return Trace{
		stage: wt.stage
		level: if wt.level > 0 { wt.level - 1 } else { 0 }
	}
}

pub fn make_trace(stage Stage, level u16) Trace {
	return Trace{
		stage: stage
		level: level
	}
}

pub fn is_type_ident(ident string) bool {
	// TODO: see if it fits to use is_builtin_type_ident here instead, depends on usage
	return ident.starts_with_capital() || is_complex_type_ident(ident)
}

const c_typed_primitive_ident_types = build_typed_primitive_ident_types()

fn build_typed_primitive_ident_types() map[string]Type {
	mut m := map[string]Type{}
	$for value in Type.values {
		if value.value in c_typed_primitives {
			m[value.name] = value.value
		}
	}
	return m
}

// typed_primitive_from returns the typed primitive `Type` of `ident`, or `none`.
pub fn typed_primitive_from(ident string) ?Type {
	return c_typed_primitive_ident_types[ident] or { return none }
}

pub fn is_primitive_type_ident(ident string) bool {
	// Optimized read just the first byte of the primitive name (i/u/f/b/c).
	if ident.len == 0 || ident[0] !in c_primitive_first_bytes {
		return false
	}
	return ident in c_typed_primitive_ident_types
}

pub fn is_complex_type_ident(ident string) bool {
	return ident in c_builtin_complex_types
}

// str_eq_at returns `true` if the tail of `s`, starting at `start`, equals `t`.
@[direct_array_access; inline]
pub fn str_eq_at(s string, start int, t string) bool {
	if start < 0 || s.len - start != t.len {
		return false
	}
	for i := 0; i < t.len; i++ {
		if s[start + i] != t[i] {
			return false
		}
	}
	return true
}

// is_type_ident_at returns `true` if the tail of `s`, starting at `start`, is a type identifier.
// NOTE: Optimized / Specialized / Allocation free variant of `is_type_ident` used for scope path components
@[direct_array_access]
pub fn is_type_ident_at(s string, start int) bool {
	if start < 0 || start >= s.len {
		return false
	}
	c := s[start]
	if c.is_capital() {
		return true
	}
	// This is a small optimization to avoid the loop below, builtin types are all lowercase type idents
	if c !in [`a`, `c`, `m`, `r`, `s`, `v`]! {
		return false
	}
	for t in c_builtin_complex_types {
		if t[0] == c && str_eq_at(s, start, t) {
			return true
		}
	}
	return false
}

// is_type_scope_ident_at returns `true` if the tail of `s`, starting at `start`, is a type scope.
// NOTE: Optimized / Specialized / Allocation free variant of `is_type_scope_ident` used for scope path components
@[direct_array_access]
pub fn is_type_scope_ident_at(s string, start int) bool {
	if start < 0 || start >= s.len {
		return false
	}
	c := s[start]
	if c == `[` || (c == `#` && start + 1 < s.len && s[start + 1] == `[`) {
		return true
	}
	if is_type_ident_at(s, start) {
		return true
	}
	if c !in c_primitive_first_bytes {
		return false
	}
	return is_primitive_type_ident(s[start..])
}

// is_type_scope_ident returns `true` if `ident` is a type scope (`<scope>.<Type>`)
pub fn is_type_scope_ident(ident string) bool {
	if ident == '' {
		return false
	}
	if ident[0] == `[` || ident.starts_with('#[') {
		return true
	}
	return is_type_ident(ident) || is_primitive_type_ident(ident)
}

pub fn is_builtin_type_ident(ident string) bool {
	return is_primitive_type_ident(ident) || is_complex_type_ident(ident)
}

// parse_integer_literal parses an integer literal (with `_` separators stripped
// and any of the `0x` / `0b` / `0o` prefixes plus an optional leading `-`) into
// a (signed_value, magnitude, negative) triple.
pub fn parse_integer_literal(s string) ?(i64, u64, bool) {
	// NOTE: ease `replace` memory operations if no `_` separator is present...
	raw := if s.contains('_') { s.replace('_', '') } else { s }
	negative := raw.starts_with('-')
	digits := if negative { raw[1..] } else { raw }
	mut u := u64(0)
	if digits.starts_with('0x') || digits.starts_with('0X') {
		u = strconv.parse_uint(digits[2..], 16, 64) or { return none }
	} else if digits.starts_with('0b') || digits.starts_with('0B') {
		u = strconv.parse_uint(digits[2..], 2, 64) or { return none }
	} else if digits.starts_with('0o') || digits.starts_with('0O') {
		u = strconv.parse_uint(digits[2..], 8, 64) or { return none }
	} else {
		u = strconv.parse_uint(digits, 10, 64) or { return none }
	}
	if negative {
		return -i64(u), u, true
	}
	return i64(u), u, false
}

// integer_fits returns `true` if `signed_value` fits into the primitive type `t` value range.
pub fn (t Type) integer_fits(signed_value i64, magnitude u64, negative bool) bool {
	if negative {
		match t {
			.i8 { return signed_value >= c_i8_min }
			.i16 { return signed_value >= c_i16_min }
			.i32, .int { return signed_value >= c_i32_min }
			.i64, .isize { return true }
			.f32, .f64 { return true }
			.u8, .u16, .u32, .u64, .usize, .char, .bool { return false }
			else { return true }
		}
	}
	match t {
		.i8 { return magnitude <= u64(c_i8_max) }
		.i16 { return magnitude <= u64(c_i16_max) }
		.i32, .int { return magnitude <= u64(c_i32_max) }
		.i64, .isize { return magnitude <= u64(c_i64_max) }
		.u8, .char { return magnitude <= c_u8_max }
		.u16 { return magnitude <= c_u16_max }
		.u32 { return magnitude <= c_u32_max }
		.u64, .usize { return magnitude <= c_u64_max }
		.f32, .f64 { return true }
		.bool { return false }
		else { return true }
	}
}
