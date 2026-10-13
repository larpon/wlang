// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
pub enum Mark {
	used
	unused
}

pub struct Code {
	has_fn_main bool
	has_context bool
	has_spawn   bool // `true` if `spawn` or `thread`
	has_chan    bool // `true` if `chan`, `<-` or `select`
	is_test     bool // `true` if a `_test.w` file (parsed in `.test` mode)
}

pub fn (c &Code) merge(src Code) {
	c.has_fn_main = c.has_fn_main || src.has_fn_main
	c.has_context = c.has_context || src.has_context
	c.has_spawn = c.has_spawn || src.has_spawn
	c.has_chan = c.has_chan || src.has_chan
	c.is_test = c.is_test || src.is_test
}

@[params]
pub struct Usage {
	is_recursive bool
	references   int
	rt_calls     int
	ct_calls     int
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

pub fn (sc &StatsComptime) stmts() u16 {
	return sc.if_stmt + sc.load_stmt + sc.code_stmt + sc.import_stmt + sc.println_stmt + sc.error_stmt + sc.for_stmt
}

pub fn (sc &StatsComptime) exprs() u16 {
	return sc.run_expr + sc.if_expr + sc.system_library_expr + sc.library_expr + sc.sizeof_expr + sc.offsetof_expr + sc.typeof_expr
}

pub fn (sc &StatsComptime) total() u16 {
	return sc.stmts() + sc.exprs()
}

pub fn (sc &StatsComptime) pending() u16 {
	return sc.total() + sc.const_expr
}

pub fn (sc &StatsComptime) add(s StatsComptime) {
	sc.if_stmt += s.if_stmt
	sc.load_stmt += s.load_stmt
	sc.code_stmt += s.code_stmt
	sc.import_stmt += s.import_stmt
	sc.println_stmt += s.println_stmt
	sc.error_stmt += s.error_stmt
	sc.run_expr += s.run_expr
	sc.if_expr += s.if_expr
	sc.system_library_expr += s.system_library_expr
	sc.library_expr += s.library_expr
	sc.sizeof_expr += s.sizeof_expr
	sc.offsetof_expr += s.offsetof_expr
	sc.typeof_expr += s.typeof_expr
	sc.dyn_member_expr += s.dyn_member_expr
	sc.for_stmt += s.for_stmt
	sc.const_expr += s.const_expr
}

pub fn (sc &StatsComptime) minus(s StatsComptime) {
	sc.if_stmt -= s.if_stmt
	sc.load_stmt -= s.load_stmt
	sc.code_stmt -= s.code_stmt
	sc.import_stmt -= s.import_stmt
	sc.println_stmt -= s.println_stmt
	sc.error_stmt -= s.error_stmt
	sc.run_expr -= s.run_expr
	sc.if_expr -= s.if_expr
	sc.system_library_expr -= s.system_library_expr
	sc.library_expr -= s.library_expr
	sc.sizeof_expr -= s.sizeof_expr
	sc.offsetof_expr -= s.offsetof_expr
	sc.typeof_expr -= s.typeof_expr
	sc.dyn_member_expr -= s.dyn_member_expr
	sc.for_stmt -= s.for_stmt
	sc.const_expr -= s.const_expr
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

pub fn (sd &StatsDesugar) total() u16 {
	return sd.enum_value_expr + sd.index_or_expr + sd.in_expr + sd.array_init_expr + sd.map_init_expr + sd.heap_init_expr + sd.string_inter_expr
}

pub fn (sd &StatsDesugar) add(s StatsDesugar) {
	sd.enum_value_expr += s.enum_value_expr
	sd.index_or_expr += s.index_or_expr
	sd.in_expr += s.in_expr
	sd.array_init_expr += s.array_init_expr
	sd.map_init_expr += s.map_init_expr
	sd.heap_init_expr += s.heap_init_expr
	sd.string_inter_expr += s.string_inter_expr
}

pub fn (sd &StatsDesugar) minus(s StatsDesugar) {
	sd.enum_value_expr -= s.enum_value_expr
	sd.index_or_expr -= s.index_or_expr
	sd.in_expr -= s.in_expr
	sd.array_init_expr -= s.array_init_expr
	sd.map_init_expr -= s.map_init_expr
	sd.heap_init_expr -= s.heap_init_expr
	sd.string_inter_expr -= s.string_inter_expr
}

pub fn (sd &StatsDefer) stmts() u16 {
	return sd.defer_stmt
}

pub fn (sd &StatsDefer) add(s StatsDefer) {
	sd.defer_stmt += s.defer_stmt
}

pub fn (sd &StatsDefer) minus(s StatsDefer) {
	sd.defer_stmt -= s.defer_stmt
}

pub struct Stats {
	comptime StatsComptime
	defer    StatsDefer
	desugar  StatsDesugar
	rewrites u16 // completed full CAT rewrite passes over the AST (should not be merged)
}

pub fn (st &Stats) add(s Stats) {
	st.comptime.add(s.comptime)
	st.defer.add(s.defer)
	st.desugar.add(s.desugar)
}

pub fn (st &Stats) minus(s Stats) {
	st.comptime.minus(s.comptime)
	st.defer.minus(s.defer)
	st.desugar.minus(s.desugar)
}

// pending_rewrite returns the number of stmts/exprs on the AST still expected to be desugared.
pub fn (st &Stats) pending_rewrite() u16 {
	return st.desugar.total() + st.defer.stmts()
}
