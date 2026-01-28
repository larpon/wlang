module w

pub const c_global_ident = 'global'
pub const c_main_fn_ident = 'main'
pub const c_main_fn_scope = 'global.main'
pub const c_main_fn_scope_id = 'global.main.main'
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
	voidptr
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
	rune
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
	// interface
	// float_literal
	// int_literal
	// aggregate
	// thread
	// comment
}

pub const c_primitives = [Type.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize,
	.f32, .f64, .char, .rune, .bool]

pub enum Keyword as u16 {
	// as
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
	sizeof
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
	unsafe
	spawn
	_end_ // NOTE: _end_ is a marker/count, not a keyword...
}

pub enum MemberType as u8 {
	field
	method
}

pub const print_identifiers = [
	'println',
	'eprintln',
	'print',
	'eprint',
]!

pub enum CompileTimeIdent {
	import
	run
	if
}

pub enum Language {
	w
	c
}

pub fn (l Language) str() string {
	return match l {
		.w { 'W' }
		.c { 'C' }
	}
}

pub enum StringLiteralKind {
	c
	raw
	w
}

pub fn (s StringLiteralKind) str() string {
	return match s {
		.c { 'c' }
		.raw { 'r' }
		.w { 'w' }
	}
}
