// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module w

import os

pub const c_global_ident = 'global'
pub const c_builtin_ident = 'builtin'
pub const c_builtin_scope = 'global.builtin'
pub const c_main_fn_ident = 'main'
pub const c_main_fn_scope = 'global.main'
pub const c_main_fn_scope_id = 'global.main.main'
pub const c_ignore_ident = '_'

pub enum BuiltinType {
	array
	context
	rune // `rune` is an `alias` to `u32`
	string
	void
	pop // TODO: remember to remove when the real builtin types arrive
}

pub fn (bt BuiltinType) ident() string {
	return match bt {
		.array { 'array' }
		.context { 'context' }
		.rune { 'rune' }
		.string { 'string' }
		.void { 'void' }
		.pop { 'pop' }
	}
}

pub const c_builtin_context_ident = BuiltinType.context.ident()
pub const c_builtin_array_ident = BuiltinType.array.ident()
pub const c_builtin_string_ident = BuiltinType.string.ident()
pub const c_builtin_rune_ident = BuiltinType.rune.ident()
pub const c_builtin_void_ident = BuiltinType.void.ident()

pub const c_builtin_complex_types = [
	BuiltinType.array.ident(),
	BuiltinType.context.ident(),
	BuiltinType.rune.ident(),
	BuiltinType.string.ident(),
	BuiltinType.void.ident(),
	BuiltinType.pop.ident(),
]!

pub const c_program_fn_ident = '<program>'
pub const c_module_fn_ident = '<module>'

pub const c_max_fn_parameters = 127
pub const c_max_closure_captures = 127
pub const c_max_struct_fields = 1023

@[flag]
pub enum Std {
	in
	out
	err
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
	// none
	string
	array_dynamic
	array_fixed
	map
	// chan
	// any
	struct
	// generic_inst
	// multi_return
	sum_type
	alias
	enum
	function
	ffi_lib // external C library bound via `$system_library` or `$library`
	// interface
	// float_literal
	// int_literal
	// aggregate
	// thread
	// comment
}

pub const c_primitives = [Type.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize,
	.f32, .f64, .char, .bool]

pub const c_primitive_first_bytes = [u8(`i`), `u`, `f`, `b`, `c`]!

pub enum Keyword as u16 {
	alias
	as
	// asm
	assert
	// atomic
	break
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
	go
	goto
	if
	import
	in
	interface
	implements
	// is
	match
	module
	mut
	nil
	// shared
	// lock
	// rlock
	none
	return
	// select
	// like
	// ilike
	// sizeof
	// isreftype
	// likely
	// unlikely
	// offsetof
	struct
	type
	// typeof
	// dump
	or
	union
	// pub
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
	load           // $load '<StringExpr>'
	run            // $run <CallExpr>()
	if             // $if <expr> { ... } $else $if { ... } $else { ... }
	system_library // $system_library 'libname' declares an FFI library binding
	library        // $library './path/to/lib.so' declares a user-supplied FFI library by path
	foreign        // $foreign <lib_ident> marks a fn as a foreign (C) function
	sizeof         // $sizeof(<TypeIdent>) evaluates to byte size of a type at compile time
	println        // $println(<expr>) prints expr to stdout at compile time, node is removed
	print          // $print(<expr>) prints expr to stdout (no newline) at compile time, node is removed
	eprintln       // $eprintln(<expr>) prints expr to stderr at compile time, node is removed
	eprint         // $eprint(<expr>) prints expr to stderr (no newline) at compile time, node is removed
	error          // $error('<message>') emits a compile error, node is removed
}

pub enum FFILibType {
	system
	user
}

pub type InputId = u16

pub struct Input {
pub:
	source    string // file path or source code
	buffer_u8 []u8   // u8 array source code
	type      InputType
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

pub fn is_builtin_type(ident string) bool {
	return ident in c_builtin_complex_types
}

pub fn is_type_ident(ident string) bool {
	return ident.starts_with_capital() || is_builtin_type(ident)
}

pub fn is_primitive_type_ident(ident string) bool {
	// Optimized read just the first byte of the primitive name (i/u/f/b/c).
	if ident.len == 0 || ident[0] !in c_primitive_first_bytes {
		return false
	}
	t := Type.from(ident) or { return false }
	return t in c_primitives
}
