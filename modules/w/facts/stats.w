// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
pub struct Code {
	has_fn_main bool
	has_context bool
	has_spawn   bool // `true` if `spawn` or `thread`
	has_chan    bool // `true` if `chan`, `<-` or `select`
	is_test     bool // `true` if a `_test.w` file (parsed in `.test` mode)
}

pub struct StatsComptime {
	if_stmt             u16
	load_stmt           u16
	code_stmt           u16
	import_stmt         u16
	println_stmt        u16
	error_stmt          u16
	run_expr            u16
	if_expr             u16
	system_library_expr u16
	library_expr        u16
	sizeof_expr         u16
	offsetof_expr       u16
	typeof_expr         u16
	dyn_member_expr     u16 // `x.$(<expr>)` dynamic member access. NOTE: NOT in `exprs()`
	for_stmt            u16
	const_expr          u16 // @namespace.ident compile-time constants
}

pub struct StatsDefer {
	defer_stmt u16
}

pub struct StatsDesugar {
	enum_value_expr   u16 // `.variant`
	index_or_expr     u16 // `expr[i] or { ... }`
	in_expr           u16 // `x in y` / `x !in y`
	array_init_expr   u16 // `[]T{...}`, `[1, 2]` (dynamic only, fixed `[N]T{...}` is *kept* in the AST currently)
	map_init_expr     u16 // `#{...}`, `#[K]V{...}`
	heap_init_expr    u16 // `&T{...}`
	string_inter_expr u16 // '`${...}`' string interpolation
}

pub struct Stats {
	comptime StatsComptime
	defer    StatsDefer
	desugar  StatsDesugar
}
