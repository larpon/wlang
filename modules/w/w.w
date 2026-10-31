// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import strconv

$load './pos.w'
$load './error.w'

pub c_global_ident :: 'global'
pub c_scope_qualifier :: ':' // Used to denote a module scope (`global.main.f:em` where `em` is a module)
pub c_builtin_ident :: 'builtin'
pub c_builtin_scope :: 'global.builtin'
pub c_main_fn_ident :: 'main'
pub c_main_fn_scope :: 'global.main'
pub c_main_fn_scope_id :: 'global.main.main'
pub c_arguments_fn_ident :: 'arguments' // builtin fn returning the program's CLI args
pub c_program_args_define :: '__w_args' // `-d` key containing the program's CLI args (`\n` separated)
pub c_program_args_fn_ident :: '__program_args' // builtin fn the CAT sets to return the `__w_args` value
pub c_target_os_define :: '__w_os' // `-d` key containing value of `-os <target>`
pub c_target_arch_define :: '__w_arch' // `-d` key containing value of `-arch <target>`
pub c_backtrace_define :: '__w_backtrace' // `-d` key set by `-backtrace`
pub c_no_bounds_checking_define :: 'no_bounds_checking' // `-d` key set by `-no-bounds-checking`
pub c_assert_failed_fn :: '__assert_failed' // builtin fn handling failed `assert`s (`cat/assert.v`)
pub c_print_backtrace_fn :: 'w_print_backtrace' // C (`cgen`) / VM (intercepted) fn for printing call stack
pub c_os_linux :: 'linux' // `@os.linux`, `-os linux`
pub c_os_windows :: 'windows' // `@os.windows`, `-os windows`
pub c_os_macos :: 'macos' // `@os.macos`, `-os macos`
pub c_os_freebsd :: 'freebsd' // `@os.freebsd`, `-os freebsd`
pub c_os_openbsd :: 'openbsd' // `@os.openbsd`, `-os openbsd`
pub c_os_android :: 'android' // `@os.android`, `-os android`
pub c_os_wasm32_emcc :: 'wasm32_emcc' // `@os.wasm32_emcc`, `-os wasm32_emcc`: Emscripten (`emcc`) builds only, an ILP32 target
pub c_arch_amd64 :: 'amd64' // `@arch.amd64`, `-arch amd64`
pub c_arch_arm64 :: 'arm64' // `@arch.arm64`, `-arch arm64`
pub c_arch_arm32 :: 'arm32' // `@arch.arm32`, `-arch arm32` ILP32 target
pub c_arch_i386 :: 'i386' // `@arch.i386`, `-arch i386` ILP32 target
pub c_ignore_ident :: '_'
pub c_builtin_ierror_ident :: 'IError' // builtin error struct type for `err` in `or { }` blocks
pub c_deferred_struct_type_ident :: '<deferred>' // struct init "type" placeholder for named arguments
pub c_defer_returned_ident :: '__w_defer_returned' // variable `$returned` is desugared to
pub c_defer_returned_err_ident :: '__w_defer_returned_err' // error returned by a `return error(...)` with active defers
pub c_poly_modify_fn_prefix :: '__w_modify_' // temp fn ident prefix for `$modify` comptime block
pub c_unused_scope_id :: '<:unused:>'

// NOTE: if adding new methods also add to is_builtin_array_or_map_method
pub c_builtin_array_ident :: 'array'
pub c_builtin_array_new_fn :: '__new_array'
pub c_builtin_array_new_init_fn :: '__new_array_init'
pub c_builtin_array_new_init_alloc_fn :: '__new_array_init_alloc'
pub c_builtin_array_method_push :: '__push'
pub c_builtin_array_method_set :: '__set'
pub c_builtin_array_method_pop :: 'pop'
pub c_builtin_array_method_clear :: 'clear'
pub c_builtin_array_method_trim :: 'trim'
pub c_builtin_array_method_clone :: 'clone'
pub c_builtin_array_method_slice_view :: 'slice_view'
pub c_builtin_array_method_slice_clone :: 'slice_clone'
pub c_builtin_array_method_insert :: 'insert'
pub c_builtin_array_method_delete :: 'delete'
pub c_builtin_array_method_delete_many :: 'delete_many'
pub c_builtin_array_method_free :: 'free'
pub c_builtin_array_method_ensure_cap :: 'ensure_cap'
pub c_builtin_array_exists_fn :: '__array_exists' // `x in <dynamic array>`

// NOTE: if adding new methods also add to is_builtin_array_or_map_method
pub c_builtin_map_ident :: 'map'
pub c_builtin_map_new_fn :: '__new_map'
pub c_builtin_map_new_alloc_fn :: '__new_map_alloc'
pub c_builtin_map_set_fn :: '__map_set'
pub c_builtin_map_get_fn :: '__map_get'
pub c_builtin_map_allocator_fn :: '__map_allocator' // `m[k]` default value allocator
pub c_builtin_map_exists_fn :: '__map_exists' // `k in m`
pub c_builtin_map_delete_fn :: '__map_delete' // `m.delete(k)`
pub c_builtin_map_free_fn :: '__map_free' // `m.free()`
pub c_builtin_map_kv_len_fn :: '__map_kv_len' // `for k, v in m` len helper
pub c_builtin_map_kv_has_index_fn :: '__map_kv_has_index' // `for k, v in m`
pub c_builtin_map_kv_key_fn :: '__map_kv_key' // `for k, v in m` key
pub c_builtin_map_kv_value_fn :: '__map_kv_value' // `for k, v in m` value
pub c_map_method_delete :: 'delete' // `m.delete(<key>)`
pub c_map_method_free :: 'free' // `m.free()`
pub c_map_method_clone :: 'clone' // `m.clone()`

// is_builtin_array_or_map_method returns `true` for a builtin `array`/`map` method name
// NOTE: only ones with own desugar / receiver handling
@[inline]
pub fn is_builtin_array_or_map_method(name string) bool {
	return name == c_builtin_array_method_push || name == c_builtin_array_method_set || name == c_builtin_array_method_pop || name == c_builtin_array_method_clear || name == c_builtin_array_method_trim || name == c_builtin_array_method_clone || name == c_builtin_array_method_slice_view || name == c_builtin_array_method_slice_clone || name == c_builtin_array_method_insert || name == c_builtin_array_method_delete || name == c_builtin_array_method_delete_many || name == c_builtin_array_method_free || name == c_builtin_array_method_ensure_cap
}

pub c_str_method :: 'str' // the magic `x.str(...)`
pub c_ptr_str_prefix :: '__wstr_ptr_' // prefix of the generated `&T` renderers (`cat/gen_str.w`)
pub c_op_eq :: '==' // user-defined `==` operator method ident

pub enum MemberKind {
	field
	method
}

pub c_op_method_idents :: [6]string{'==', '!=', '<', '<=', '>', '>='} // valid operator ("overload") method names (e.g. `fn (a &Foo) == (b &Foo) bool`)
pub c_arith_op_method_idents :: [5]string{'+', '-', '*', '/', '%'} // valid arithmetic operator method names

// c_const_mutating_methods are builtin `array`/`map` methods that modify the receiver
pub c_const_mutating_methods :: [10]string{
	'__push',
	'__set',
	'clear',
	'delete',
	'delete_many',
	'ensure_cap',
	'free',
	'insert',
	'pop',
	'trim',
}

pub c_or_err_ident :: 'err' // identifier for error value inside `or { }` blocks

pub c_cmp_module :: 'cmp' // `cmp` module ident

pub c_typeinfo_ident :: 'TypeInfo' // builtin type introspection struct (`$typeof(T)` value)
pub c_typeinfo_sub_ident :: 'SubTypeInfo' // builtin sub type info struct (the `TypeInfo` fields below)
pub c_typeinfo_elem_field :: 'elem' // `TypeInfo` pointer/array/fixed array element info field
pub c_typeinfo_key_field :: 'key' // `TypeInfo` map key info field
pub c_typeinfo_value_field :: 'value' // `TypeInfo` map value info field

pub c_typeinfo_kind_primitive :: 'primitive'
pub c_typeinfo_kind_pointer :: 'pointer'
pub c_typeinfo_kind_array :: 'array'
pub c_typeinfo_kind_fixed_array :: 'fixed_array'
pub c_typeinfo_kind_map :: 'map'
pub c_typeinfo_kind_struct :: 'struct'
pub c_typeinfo_kind_union :: 'union'
pub c_typeinfo_kind_enum :: 'enum'
pub c_typeinfo_kind_fn :: 'fn'
pub c_typeinfo_kind_string :: 'string'
pub c_typeinfo_kind_rune :: 'rune'
pub c_typeinfo_kind_void :: 'void'
pub c_cmp_eq_fn :: 'eq' // `cmp.eq` compare (poly) fn ident
pub c_cmp_exists_fn :: 'exists' // `cmp.exists` membership (poly) fn ident

pub c_builtin_any_ident :: 'any'
pub c_builtin_context_ident :: 'context'
pub c_builtin_rune_ident :: 'rune'
pub c_builtin_int_ident :: 'int'
pub c_builtin_f64_ident :: 'f64'
pub c_builtin_bool_ident :: 'bool'
pub c_builtin_string_ident :: 'string'
pub c_builtin_void_ident :: 'void'
pub c_builtin_nil_ident :: 'nil'
pub c_builtin_none_ident :: 'none'
pub c_builtin_error_ident :: 'error' // builtin `error(msg, code: n)`

// `struct string` field names (see "builtin/string.w")
pub c_string_str_field :: 'str'
pub c_string_len_field :: 'len'

// builtin complex types (not spelled with a capital letter)
pub c_builtin_complex_types :[7]string: [
	c_builtin_any_ident,
	c_builtin_array_ident,
	c_builtin_context_ident,
	c_builtin_map_ident,
	c_builtin_rune_ident,
	c_builtin_string_ident,
	c_builtin_void_ident,
]

// is_complex_type_ident returns `true` if `ident` is a builtin complex type.
pub fn is_complex_type_ident(ident string) bool {
	if int(ident.len) < 3 || int(ident.len) > 7 {
		return false
	}
	return ident in c_builtin_complex_types
}

// typed primitive type names
pub c_typed_primitive_idents :[15]string: [
	'i8',
	'i16',
	'i32',
	'int',
	'i64',
	'isize',
	'u8',
	'u16',
	'u32',
	'u64',
	'usize',
	'f32',
	'f64',
	'char',
	'bool',
]

// is_primitive_type_ident returns `true` if `ident` is a typed primitive.
pub fn is_primitive_type_ident(ident string) bool {
	if int(ident.len) < 2 || int(ident.len) > 5 {
		return false
	}
	return ident in c_typed_primitive_idents
}

// str_view returns `s[start..end]` as a view into `s` (no allocation).
// The view is valid for as long as `s` is.
pub fn str_view(s string, start int, end int) string {
	if end <= start || start < 0 || end > int(s.len) {
		return ''
	}
	return string{str: s.str + start, len: u32(end - start)}
}

// scope_is returns `true` if `scope_id` equals `global.<alias_name>` (no allocation).
pub fn scope_is(scope_id string, alias_name string) bool {
	gl := int(c_global_ident.len)
	if int(scope_id.len) != gl + 1 + int(alias_name.len) {
		return false
	}
	if !scope_id.starts_with(c_global_ident) || scope_id.at(gl) != `.` {
		return false
	}
	return str_view(scope_id, gl + 1, int(scope_id.len)) == alias_name
}

// scope_within returns `true` if `scope_id` is `global.<alias_name>` or below it (no allocation).
pub fn scope_within(scope_id string, alias_name string) bool {
	gl := int(c_global_ident.len)
	al := int(alias_name.len)
	if int(scope_id.len) < gl + 1 + al {
		return false
	}
	if !scope_id.starts_with(c_global_ident) || scope_id.at(gl) != `.` {
		return false
	}
	if str_view(scope_id, gl + 1, gl + 1 + al) != alias_name {
		return false
	}
	return int(scope_id.len) == gl + 1 + al || scope_id.at(gl + 1 + al) == `.`
}

// is_builtin_type_ident returns `true` if `ident` is a builtin type.
@[inline]
pub fn is_builtin_type_ident(ident string) bool {
	return is_primitive_type_ident(ident) || is_complex_type_ident(ident)
}

// is_type_ident returns `true` if `ident` is a type.
pub fn is_type_ident(ident string) bool {
	if int(ident.len) == 0 {
		return false
	}
	first := ident.at(0)
	if first >= `A` && first <= `Z` {
		return true
	}
	return is_complex_type_ident(ident)
}

// is_type_scope_ident_at returns `true` if the scope segment of `s` starting at `start` names a
// type scope (`<scope>.<Type>`, `<scope>.[]T`, `<scope>.#[K]V`, `<scope>.<prim>`).
pub fn is_type_scope_ident_at(s string, start int) bool {
	if start < 0 || start >= int(s.len) {
		return false
	}
	c := s.at(start)
	if c == `[` || (c == `#` && start + 1 < int(s.len) && s.at(start + 1) == `[`) {
		return true
	}
	seg := str_view(s, start, int(s.len))
	if is_type_ident(seg) {
		return true
	}
	return is_primitive_type_ident(seg)
}

pub c_map_key_kind_int :: 0
pub c_map_key_kind_string :: 1

pub c_attr_params :: 'params' // `@[params]` attribute on struct/union declarations
pub c_attr_foreign :: 'foreign' // `@[foreign: <lib>]` attribute on C interop type declarations
pub c_attr_typedef :: 'typedef' // `@[typedef]` attribute on C interop type declarations
pub c_attr_shadow :: 'shadow' // `@[shadow]` allows an `alias` method to shadow the aliased type's method
pub c_attr_size :: 'size' // `@[size: <bytes>]` C size of a `@[foreign]` struct/union
pub c_attr_align :: 'align' // `@[align: <bytes>]` C alignment of a `@[foreign]` struct/union
pub c_attr_noreturn :: 'noreturn' // `@[noreturn]` fn that never returns to its caller
pub c_attr_inline :: 'inline' // `@[inline]` asks the C compiler to inline the fn
pub c_attr_w_allocator_bootstrap :: 'w_allocator_bootstrap' // `@[w_allocator_bootstrap]` prevents heap allocations via `__heap_alloc`/`context.@allocator`

pub c_mem_module :: 'mem' // `mem` module ident
pub c_mem_scope_id :: '${c_global_ident}.${c_mem_module}' // scope path `mem` module

// HACK: ... or hack-ish to keep track of temp/error arenas in spawned threads
pub c_mem_thread_arena_fn :: '__thread_arena'
pub c_mem_thread_arena_end_fn :: '__thread_arena_end'

pub c_allocator_ident :: 'Allocator' // `mem.Allocator` struct ident
pub c_mem_allocator :: '${c_mem_module}.${c_allocator_ident}' // `mem.Allocator`
pub c_at_allocator_key :: '@allocator' // `@allocator:` init key of `&T{}`, `[]T{}` and `#[K]V{}` inits
pub c_allocator_field :: c_at_allocator_key // `context.@allocator` field ident

pub c_spread_init_key :: '...' // `T{...src, f: v}` struct init spread

pub c_builtin_heap_alloc_fn :: '__heap_alloc' // builtin for allocating a type on the heap (`&T{...}`)
pub c_builtin_fixed_index_fn :: '__fixed_index' // builtin checking a fixed array index (`cat/fixed_array.w`)

pub c_array_init_key :: 'init'
pub c_array_cap_field :: 'cap'
pub c_array_len_field :: 'len'

pub c_comptime_foreign_ident :: 'foreign'

pub c_async_module :: 'async' // `async` module ident
pub c_async_scope_id :: 'global.async'
pub c_sync_module :: 'sync' // `async.sync` module ident (`chan T`, `<-`, `select`)
pub c_sync_import :: 'async.sync' // `$import async.sync`
pub c_sync_scope_id :: 'global.sync'
pub c_async_thread_start_fn :: '__thread_start'
pub c_async_thread_detach_fn :: '__thread_detach'
pub c_async_yield_fn :: 'yield'
pub c_async_thread_ident :: 'Thread' // `async.Thread.<$T>` (type of `spawn <call returning T>`)
pub c_async_void_thread_ident :: 'VoidThread' // `async.VoidThread` (type of `spawn <call returning nothing / void>`)
pub c_async_handle_ident :: 'Handle'
pub c_thread_type_ident :: 'thread'

// For `chan` / `<-` / `select` support via the `async` module
pub c_sync_chan_ident :: 'Chan' // `sync.Chan.<$T>` (type of `chan T`)
pub c_sync_channel_ident :: 'Channel' // `sync.Channel` (the channel `sync.Chan.<$T>` wraps)
pub c_sync_direction_ident :: 'Direction' // `sync.Direction` (`select` transfer direction)
pub c_sync_new_chan_fn :: '__new_chan' // `chan T{cap: n}`
pub c_sync_channel_select_fn :: 'channel_select' // `select { ... }`
pub c_chan_channel_field :: 'ch' // `sync.Chan.<$T>`'s `&Channel` field
pub c_chan_cap_field :: 'cap' // `chan T{cap: n}` and `ch.cap`
pub c_chan_len_field :: 'len' // `ch.len`
pub c_chan_closed_field :: 'closed' // `ch.closed`
pub c_chan_len_method :: '__len'
pub c_chan_closed_method :: '__closed'
pub c_chan_cap_method :: '__cap'
pub c_chan_popval_method :: '__popval' // `<-ch`
pub c_chan_option_popval_method :: '__option_popval' // `<-ch or { }` / `<-ch!`
pub c_chan_guard_popval_method :: '__guard_popval' // `if x := <-ch { }`
pub c_chan_pushval_method :: '__pushval' // `ch <- x`
pub c_chan_option_pushval_method :: '__option_pushval' // `ch <- x or { }` / `ch <- x!`
pub c_chan_elem_method :: '__elem' // `select` push object
pub c_chan_zero_elem_method :: '__zero_elem' // `select` pop object
pub c_array_free_method :: 'free'
pub c_select_tmp_prefix :: '__select_' // `select` temporaries

pub c_temp_allocator_field :: 'temp_allocator' // `context.temp_allocator` field ident
pub c_error_allocator_field :: 'error_allocator' // `context.error_allocator` field ident

pub c_cflag_tag :: 'c' // `$flag .c <text>`
pub c_ldflag_tag :: 'ld' // `$flag .ld <text>`

pub c_async_thread_handle_field :: 'h' // OS thread handle field (on both thread types!)
pub c_async_thread_result_field :: 'ret' // `async.Thread.<$T>`'s `&$T` result field

pub c_array_data_field :: 'data'
pub c_array_elem_size_field :: 'elem_size'
pub c_array_elem_type_field :: 'elem_type'

// Std selects which standard streams the VM's `print` family reaches (a bit set,
// V's `@[flag]` enum: `in` = 1, `out` = 2, `err` = 4).
pub enum Std {
	in  = 1
	out = 2
	err = 4
	all = 7 // every stream (V's `~w.Std.zero()`)
}

// has returns `true` if `flag` is set in `s`.
@[inline]
pub fn (s Std) has(flag Std) bool {
	return (int(s) & int(flag)) != 0
}

// std_all returns a `Std` with every stream set (V's `~w.Std.zero()`).
pub fn std_all() Std {
	return Std.all
}

// Hints is a bit set of declaration hints (V's `@[flag]` enum: `const` = 1,
// `compile_time_const` = 2).
// NOTE: a W enum rejects a cast to a value no variant declares, so every combination is a
// variant: `zero` is V's `w.Hints.zero()` and `all` is `.const | .compile_time_const`
pub enum Hints {
	zero               = 0
	const              = 1
	compile_time_const = 2
	all                = 3
}

// has returns `true` if `flag` is set in `h`.
@[inline]
pub fn (h Hints) has(flag Hints) bool {
	return (int(h) & int(flag)) != 0
}

// set returns `h` with `flag` set.
// NOTE: V's `set` sets the flag in place, a W method can not mutate its receiver
@[inline]
pub fn (h Hints) set(flag Hints) Hints {
	return Hints(int(h) | int(flag))
}

// clear returns `h` with `flag` cleared.
// NOTE: V's `clear` clears the flag in place, a W method can not mutate its receiver
@[inline]
pub fn (h Hints) clear(flag Hints) Hints {
	return Hints(int(h) & ~int(flag))
}

pub enum Backend {
	vm // software bytecode VM (default)
	c // C99 transpiler (cgen)
}

pub c_supported_backends :[2]string: ['vm', 'c']

pub c_compilation_failed :: 'compilation failed:'

pub struct BuildEnv {
	backend Backend
	prod    bool
	defines #[string]string // `-d flag_name` / `-d flag_name=value` compile-time defines
}

pub fn (e &BuildEnv) define(name string) ?string {
	return e.defines[name] or { return none }
}

@[inline]
pub fn (e &BuildEnv) has_define(name string) bool {
	return name in e.defines
}

pub fn (e &BuildEnv) target_os() string {
	if c_target_os_define in e.defines {
		return e.defines[c_target_os_define]
	}
	return ''
}

pub fn (e &BuildEnv) target_arch() string {
	if c_target_arch_define in e.defines {
		return e.defines[c_target_arch_define]
	}
	return ''
}

pub c_keyword_if_ident :: 'if'
pub c_keyword_else_ident :: 'else'
pub c_keyword_struct_ident :: 'struct'
pub c_keyword_union_ident :: 'union'
pub c_keyword_enum_ident :: 'enum'
pub c_keyword_alias_ident :: 'alias'

pub c_pub_decl_prefix :: 'pub ' // `pub `

pub c_program_fn_ident :: '<program>'
pub c_module_fn_ident :: '<module>'

pub c_max_fn_parameters :: 254 // 256 - context - receiver
pub c_max_closure_captures :: 127
pub c_max_struct_fields :: 1023

// First byte of every primitive type name (`i`/`u`/`f`/`b`/`c`), for a fast ident test.
pub c_primitive_first_bytes :[5]u8: [`i`, `u`, `f`, `b`, `c`]

// The builtin print functions, always available without import.
c_print_println :: 'println'
c_print_eprintln :: 'eprintln'
c_print_print :: 'print'
c_print_eprint :: 'eprint'

// is_print_ident returns `true` if `ident` is one of the builtin print functions.
pub fn is_print_ident(ident string) bool {
	return ident == c_print_println || ident == c_print_eprintln || ident == c_print_print || ident == c_print_eprint
}

pub alias InputId = u16

pub struct Input {
	source    string // file path or source code
	buffer_u8 []u8 // u8 array source code
	type      InputType
}

pub fn (i &Input) free() {
	// i.source.free()
	i.buffer_u8.free()
}

pub fn (i &Input) to(input_type InputType, a mem.Allocator) !Input {
	alloc :: __pick_allocator(a, context.@allocator)
	match input_type {
		.buffer_u8 {
			match i.type {
				.code {
					return Input{
						source:    i.source // <memory> ??
						buffer_u8: i.source.bytes(alloc)
						type:      .buffer_u8
					}
				}
				.file {
					return Input{
						source:    i.source
						buffer_u8: os.read_bytes(i.source, alloc) or {
							return error('could not read input file "${i.source}"'@error)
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
			return error('unsupported input conversion from "${i.type}" to "${input_type}"'@error)
		}
	}
}

pub fn (i &Input) dump(a mem.Allocator) {
	alloc :: __pick_allocator(a, context.@allocator)
	match i.type {
		.code {
			eprintln('${i.type}:')
			eprintln(i.source)
		}
		.file {
			eprintln('${i.type}: ${i.source}:')
			eprintln(os.read_file(i.source, alloc) or {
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
	stage Stage
	level u16
}

pub fn (t Trace) indent(str string) string {
	return str.repeat(int(t.level))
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

pub struct ParseIntegerLiteralRetRes {
	signed    i64
	magnitude u64
	negative  bool
}

// parse_integer_literal parses an integer literal (with `_` separators and any of the
// `0x` / `0b` / `0o` prefixes plus an optional leading `-`) into a signed value, its
// magnitude and the sign.
// NOTE: port: W has no tuples
pub fn parse_integer_literal(s string, a mem.Allocator) ?ParseIntegerLiteralRetRes {
	negative := s.starts_with('-')
	digits := if negative { s.trim_string_left('-', a) } else { s }

	base := if digits.starts_with('0x') || digits.starts_with('0X') || digits.starts_with('0b') || digits.starts_with('0B')
		|| digits.starts_with('0o') || digits.starts_with('0O') {
		0
	} else {
		10
	}
	r := strconv.common_parse_uint2(digits, base, 64)
	if negative {
		a.free(digits.str)
	}
	if r.err != 0 {
		return none
	}
	if negative {
		return ParseIntegerLiteralRetRes{
			signed:    -i64(r.value)
			magnitude: r.value
			negative:  true
		}
	}
	return ParseIntegerLiteralRetRes{
		signed:    i64(r.value)
		magnitude: r.value
		negative:  false
	}
}

// article returns the English indefinite article (`a`/`an`) for `word` (the host's `util.article`).
pub fn article(word string) string {
	return if int(word.len) > 0
		&& (word[0] == `a` || word[0] == `e` || word[0] == `i` || word[0] == `o` || word[0] == `u`) {
		'an'
	} else {
		'a'
	}
}
