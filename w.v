module w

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
	// array_dynamic
	array_fixed
	// map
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
}

pub const keywords = [
	// 'as',
	// 'asm',
	'assert',
	// 'atomic',
	'break',
	'const',
	'continue',
	'defer',
	'else',
	'enum',
	'true',
	'false',
	'fn',
	'for',
	// 'global',
	'go',
	'goto',
	'if',
	'import',
	'in',
	'interface',
	'implements',
	// 'is',
	'match',
	'module',
	'mut',
	'nil',
	// 'shared',
	// 'lock',
	// 'rlock',
	'none',
	'return',
	// 'select',
	// 'like',
	// 'ilike',
	'sizeof',
	// 'isreftype',
	// 'likely',
	// 'unlikely',
	// 'offsetof',
	'struct',
	'type',
	// 'typeof',
	// 'dump',
	'or',
	'union',
	// 'pub',
	// 'static',
	// 'volatile',
	'unsafe',
	'spawn',
]!

pub const print_identifiers = [
	'println',
	'eprintln',
	'print',
	'eprint',
]!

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
