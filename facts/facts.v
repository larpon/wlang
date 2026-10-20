// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module facts

import os
import w
import w.ast
import w.dag
import w.target
import w.types

// builtin_type_of returns the (resolved) builtin type of `ident` (e.g. `array`, `map`), or `none`.
pub fn (f &Facts) builtin_type_of(ident string) ?types.Type {
	gkey := ScopeKey.from_id(w.c_global_ident)
	types_type_opt, _ := f.find_type(ident, gkey)
	types_type := types_type_opt?
	return f.resolve_type(types_type, gkey, nested: true, alias: true, ptr: false)
}

// target_os returns the `-os` target OS, or `''`.
pub fn (f &Facts) target_os() string {
	return f.env.target_os()
}

// target_arch returns the `-arch` target architecture, or `''`.
pub fn (f &Facts) target_arch() string {
	return f.env.target_arch()
}

// data_layout returns the target data layout, including the layout of the builtin `array`/`map` types.
pub fn (f &Facts) data_layout() target.DataLayout {
	mut dl := target.for_target(f.target_os(), f.target_arch())
	dl.foreign = f.foreign_layouts.clone()
	array_type := f.builtin_type_of(w.c_builtin_array_ident) or { return dl }
	map_type := f.builtin_type_of(w.c_builtin_map_ident) or { return dl }
	dl.set_builtin_types(array_type, map_type)
	return dl
}

const c_builtin_scope_sub = '${w.c_builtin_scope}.'

pub const c_default_key = ScopeKey{
	scope_id: '${w.c_global_ident}.${w.c_main_fn_ident}'
}

pub enum Mark {
	used
	unused
}

pub struct Code {
pub mut:
	has_fn_main bool
	has_context bool
	has_spawn   bool // `true` if `spawn` or `thread`
	has_chan    bool // `true` if `chan`, `<-` or `select`
	is_test     bool // `true` if a `_test.w` file (parsed in `.test` mode)
}

pub fn (mut c Code) merge(src Code) {
	c.has_fn_main = c.has_fn_main || src.has_fn_main
	c.has_context = c.has_context || src.has_context
	c.has_spawn = c.has_spawn || src.has_spawn
	c.has_chan = c.has_chan || src.has_chan
	c.is_test = c.is_test || src.is_test
}

pub enum CFlagKind {
	line   // raw C "#<...>" line e.g. `#include <SDL.h>` or `#define FOO 1`
	cflag  // C compiler flag (`$flag .c <text>`)
	ldflag // linker flag (`$flag .ld <text>`)
}

pub struct CFlag {
pub:
	kind CFlagKind
	lib  string // the FFI library identifier the flag is supposed to be tied to
	text string // raw text, e.g. '#include <SDL.h>' or '-lSDL3'
}

@[noinit]
pub struct Facts {
mut:
	inputs []w.Input
pub mut:
	key             ScopeKey = c_default_key
	code            Code
	stats           Stats // active stats for the *current* parsed/finalized AST
	ast_stats       map[string]Stats
	all_imports     []string // TODO: seems like facts.modules is starting to be more reliable source of truth? Remove this ...
	scopes          map[string]&Scope
	module_scopes   map[string][]string // key: module alias -> ids of the scopes its import made (its scope table)
	transferred     map[string]bool     // ids of the scopes `transfer_scopes` shared in from the importing code
	modules         map[string]ast.AST
	env             &w.BuildEnv = unsafe { nil } // build configuration, valid while the compile that set it runs
	c_flags         []CFlag                   // flags passed to the C backend
	foreign_layouts map[string]target.CLayout // Layout declared by `@[foreign: <lib>; size: <bytes>]`, key: `<scope_id>.<ident>`

	// TODO: used by VM compiler instances... should they live here?
	access_table map[string]&AccessTable // key = AST.scope_id

	// DAG
	solver dag.Solver
}

pub struct StatsComptime {
pub mut:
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
	return sc.if_stmt + sc.load_stmt + sc.code_stmt + sc.import_stmt + sc.println_stmt +
		sc.error_stmt + sc.for_stmt
}

pub fn (sc &StatsComptime) exprs() u16 {
	return sc.run_expr + sc.if_expr + sc.system_library_expr + sc.library_expr + sc.sizeof_expr +
		sc.offsetof_expr + sc.typeof_expr
}

pub fn (sc &StatsComptime) total() u16 {
	return sc.stmts() + sc.exprs()
}

pub fn (sc &StatsComptime) pending() u16 {
	return sc.total() + sc.const_expr
}

pub fn (mut sc StatsComptime) add(s StatsComptime) {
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

pub fn (mut sc StatsComptime) minus(s StatsComptime) {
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
pub mut:
	defer_stmt u16
}

pub struct StatsDesugar {
pub mut:
	enum_value_expr   u16 // `.variant`
	index_or_expr     u16 // `expr[i] or { ... }`
	in_expr           u16 // `x in y` / `x !in y`
	array_init_expr   u16 // `[]T{...}`, `[1, 2]` (dynamic only, fixed `[N]T{...}` is *kept* in the AST currently)
	map_init_expr     u16 // `#{...}`, `#[K]V{...}`
	heap_init_expr    u16 // `&T{...}`
	string_inter_expr u16 // '`${...}`' string interpolation
}

pub fn (sd &StatsDesugar) total() u16 {
	return sd.enum_value_expr + sd.index_or_expr + sd.in_expr + sd.array_init_expr +
		sd.map_init_expr + sd.heap_init_expr + sd.string_inter_expr
}

pub fn (mut sd StatsDesugar) add(s StatsDesugar) {
	sd.enum_value_expr += s.enum_value_expr
	sd.index_or_expr += s.index_or_expr
	sd.in_expr += s.in_expr
	sd.array_init_expr += s.array_init_expr
	sd.map_init_expr += s.map_init_expr
	sd.heap_init_expr += s.heap_init_expr
	sd.string_inter_expr += s.string_inter_expr
}

pub fn (mut sd StatsDesugar) minus(s StatsDesugar) {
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

pub fn (mut sd StatsDefer) add(s StatsDefer) {
	sd.defer_stmt += s.defer_stmt
}

pub fn (mut sd StatsDefer) minus(s StatsDefer) {
	sd.defer_stmt -= s.defer_stmt
}

pub struct Stats {
pub mut:
	comptime StatsComptime
	defer    StatsDefer
	desugar  StatsDesugar
	rewrites u16 // completed full CAT rewrite passes over the AST (should not be merged)
}

pub fn (mut st Stats) add(s Stats) {
	st.comptime.add(s.comptime)
	st.defer.add(s.defer)
	st.desugar.add(s.desugar)
}

pub fn (mut st Stats) minus(s Stats) {
	st.comptime.minus(s.comptime)
	st.defer.minus(s.defer)
	st.desugar.minus(s.desugar)
}

// pending_rewrite returns the number of stmts/exprs on the AST still expected to be desugared.
pub fn (st &Stats) pending_rewrite() u16 {
	return st.desugar.total() + st.defer.stmts()
}

pub fn (mut f Facts) update_usage(parent_scope_id string, ident_scope_id string, call_usage Usage) {
	f.access_table.add_synthetic(w.c_main_fn_scope_id, Access{
		kind:            .fn_call
		parent_scope_id: parent_scope_id
		target_scope_id: ident_scope_id
		contrib:         call_usage
	})
}

// TODO: this is currently only used for some last stage sanity checks
pub fn (f &Facts) calls() map[string]Usage {
	mut call_s := map[string]Usage{}
	for _, t in f.access_table {
		for _, a in t.access {
			f.merge_access_into(mut call_s, a)
		}
		for a in t.synthetic {
			f.merge_access_into(mut call_s, a)
		}
	}
	return call_s
}

fn (f &Facts) merge_access_into(mut call_s map[string]Usage, a Access) {
	if a.target_scope_id == '' {
		return
	}
	if a.kind == .const_ref || a.kind == .type_ref {
		// currently only const / type references are tracked for reachability
		return
	}
	if a.contrib.references == 0 && a.contrib.rt_calls == 0 && a.contrib.ct_calls == 0 {
		// E.g. `.field` currently have no usage tracking
		return
	}

	mut key := ScopeKey.from_id(a.target_scope_id)
	ident := if key.components() > 1 { key.pop() } else { key.last() }
	ident_type, _ := f.find_type_or_error(ident, key) or {
		// NOTE: leave this panic alone. It is a good at revealing / checking for missing types.
		//
		// Often the panic can be "worked around" in higher layers of the code.
		// For example: call sites should avoid calling `Facts.calls()` on an AST / program that has errors
		panic('(${@FILE_LINE}) unknown type: ${err.msg()}')
	}
	if ident_type !is types.FnType {
		return
	}
	if call_s[a.target_scope_id].is_recursive == false && a.parent_scope_id == a.target_scope_id {
		call_s[a.target_scope_id].is_recursive = true
	}
	call_s[a.target_scope_id].references += a.contrib.references
	call_s[a.target_scope_id].rt_calls += a.contrib.rt_calls
	call_s[a.target_scope_id].ct_calls += a.contrib.ct_calls
}

// copy_inputs_from copies the input registry from src into f so that input_ids
// stamped by src's lexer can be resolved by f (e.g. for relative $load paths).
pub fn (mut f Facts) copy_inputs_from(src &Facts) {
	f.inputs = src.inputs.clone()
}

pub fn (mut f Facts) register_input(input w.Input) w.InputId {
	// NOTE: for files, reuse id if it is already registered
	if input.type == .file {
		for i, existing_input in f.inputs {
			if existing_input.source == input.source {
				return w.InputId(u16(i + 1))
			}
		}
	}
	f.inputs << input
	return w.InputId(u16(f.inputs.len))
}

pub fn (f &Facts) get_input(id w.InputId) ?w.Input {
	return f.inputs[int(id) - 1] or { none }
}

// WARNING:only use for the specific parallel jobs in `do_parse_job` in `cat/parallel_notd_no_parallel.v`...
// set_input_parallel_use_only stores `input` at fixed `id` slots so inputs in Facts in worker threads resolves the
// same input_ids as the Facts that registered the input...
@[unsafe]
pub fn (mut f Facts) set_input_parallel_use_only(id w.InputId, input w.Input) {
	if id == 0 {
		return
	}
	for f.inputs.len < int(id) {
		f.inputs << w.Input{}
	}
	f.inputs[int(id) - 1] = input
}

// code_root returns the absolute directory of the "main" input file (same as `@code.root`).
pub fn (f &Facts) code_root() string {
	if input := f.get_input(w.InputId(1)) {
		if input.type == .file {
			return os.dir(os.real_path(input.source))
		}
	}
	return os.getwd() // NOTE: CWD for e.g. string input programs
}

// code_dir returns the absolute directory of the input file `input_id` (same as `@code.dir`), or `code_root()`
// if the input is not a file.
pub fn (f &Facts) code_dir(input_id w.InputId) string {
	if input := f.get_input(input_id) {
		if input.type == .file {
			return os.dir(os.real_path(input.source))
		}
	}
	return f.code_root()
}

// record_c_flag records a single entry of a `$c <lib> { ... }` block.
// `@code.root` resolves to *entry file*'s directory.
// `@code.dir` resolves to directory of the *source file* the `$flag` is in.
pub fn (mut f Facts) record_c_flag(kind CFlagKind, lib string, text string, pos w.Pos) {
	if kind == .line && !text.starts_with('#') {
		panic('(${@FILE_LINE}) a `\$c` raw C line must start with `#`, got `${text}`')
	}
	mut resolved := text
	if text.contains('@code.') {
		// derrive directory from the `pos` of the `$c` block
		resolved = text.replace('@code.root', f.code_root()).replace('@code.dir', f.code_dir(pos.input_id))
	}
	f.c_flags << CFlag{
		kind: kind
		lib:  lib
		text: resolved
	}
}

@[params]
pub struct Usage {
pub mut:
	is_recursive bool
	references   int
	rt_calls     int
	ct_calls     int
}

@[noinit]
pub struct ScopeKey {
pub mut:
	scope_id string // dot separated scope path (e.g. `global.main.Foo.method`)
	//
	anon_scopes u32
	for_scopes  u32
}

pub fn ScopeKey.default() ScopeKey {
	return c_default_key
}

pub fn ScopeKey.from_id(string_with_dots string) ScopeKey {
	assert string_with_dots.len > 0 && string_with_dots[0] != `.`
	return ScopeKey{
		scope_id: string_with_dots
	}
}

// nth_dot returns the index of the `n`th (1-based) `.` in the path, `-1` if none/fewer.
@[direct_array_access; inline]
fn (k &ScopeKey) nth_dot(n int) int {
	mut cnt := 0
	for i := 0; i < k.scope_id.len; i++ {
		if k.scope_id[i] == `.` {
			cnt++
			if cnt == n {
				return i
			}
		}
	}
	return -1
}

// components returns the amount of path components in the key.
pub fn (k &ScopeKey) components() int {
	return if k.scope_id.len == 0 { 0 } else { k.scope_id.count('.') + 1 }
}

// last_start returns the index in `scope_id` where the last path component starts.
@[inline]
pub fn (k &ScopeKey) last_start() int {
	return k.scope_id.last_index_u8(`.`) + 1
}

// last returns the last path component, empty string otherwise.
pub fn (k &ScopeKey) last() string {
	return k.scope_id.all_after_last('.')
}

// drop_last removes the last path component (similar to `pop` but without returning the removed part).
pub fn (mut k ScopeKey) drop_last() {
	assert k.scope_id.len > 0
	idx := k.scope_id.last_index_u8(`.`)
	k.scope_id = if idx < 0 { '' } else { k.scope_id[..idx] }
}

// pop removes and returns the last path component.
pub fn (mut k ScopeKey) pop() string {
	assert k.scope_id.len > 0
	last := k.last()
	k.drop_last()
	return last
}

// trim shortens the key to at most `n` path components. `n` can be negative.
pub fn (mut k ScopeKey) trim(n int) {
	if n <= 0 {
		k.scope_id = ''
		return
	}
	idx := k.nth_dot(n)
	if idx >= 0 {
		k.scope_id = k.scope_id[..idx]
	}
}

pub fn (mut k ScopeKey) add(s string) {
	k.scope_id = if k.scope_id.len == 0 { s } else { '${k.scope_id}.${s}' }
}

pub fn (k &ScopeKey) id() string {
	return k.scope_id
}

pub fn (k &ScopeKey) top_level_id() string {
	idx := k.nth_dot(3)
	return if idx < 0 { k.scope_id } else { k.scope_id[..idx] }
}

pub fn (k &ScopeKey) module_id() string {
	if k.scope_id.len == 0 {
		panic('(${@FILE_LINE}) can not get cur_module_id...')
	}
	idx := k.nth_dot(2)
	return if idx < 0 { k.scope_id } else { k.scope_id[..idx] }
}

pub fn join_scope_id(a string, b string) string {
	n := a.len + 1 + b.len
	mut res := unsafe { malloc_noscan(n + 1) }
	unsafe {
		vmemcpy(res, a.str, a.len)
		res[a.len] = `.`
		vmemcpy(res + a.len + 1, b.str, b.len)
		res[n] = 0
		return tos(res, n)
	}
}

pub fn Facts.new() &Facts {
	mut f := &Facts{}
	f.init_builtin_types() or {
		panic('(${@FILE_LINE}) init_builtin_types failed that should never happen: ${err.msg()}')
	}
	$if trace_facts ? {
		eprintln('> facts new (${ptr_str(f)})...')
	}
	return f
}

pub fn (mut f Facts) free() {
	unsafe {
		for _, s in f.scopes {
			mut sc := s
			sc.objects.free()
			free(sc)
		}
		f.scopes.free()
		for _, mut m in f.modules {
			m.free()
		}
		f.modules.free()
		f.module_scopes.free()
		f.transferred.free()
		f.access_table.free_tables()
		f.inputs.free()
		free(f)
	}
}

pub fn (mut f Facts) free_after_merge(dst &Facts) {
	unsafe {
		for scope_id, s in f.scopes {
			if dst_scope := dst.scopes[scope_id] {
				if dst_scope == s {
					continue
				}
			}
			mut sc := s
			sc.objects.free()
			free(sc)
		}
		f.scopes.free()
		f.modules.free()
		f.module_scopes.free()
		f.transferred.free()
		f.solver.free()
		f.ast_stats.free()
		f.all_imports.free()
		f.c_flags.free()
		f.foreign_layouts.free()
		f.access_table.free_tables()
		f.inputs.free()
		free(f)
	}
}

pub fn (mut f Facts) scope(key ScopeKey) &Scope {
	k := key.id()
	return f.scopes[k] or {
		// NOTE: cloned so `find_object` can use a "view"
		name := k.clone()
		s := Scope.new(name)
		f.scopes[name] = s
		s
	}
}

pub fn (mut f Facts) cur_scope() &Scope {
	return f.scope(f.key)
}

pub fn (mut f Facts) cur_scope_id() string {
	scope_id := f.key.id()
	_ := f.scopes[scope_id] or {
		s := Scope.new(scope_id)
		f.scopes[scope_id] = s
		s
	}
	return scope_id
}

pub fn (mut f Facts) find_scope(key ScopeKey) ?&Scope {
	k := key.id()
	return f.scopes[k] or { none }
}

@[params]
pub struct FindConfig {
pub:
	refs             bool
	var_refs         bool = true
	module_scopes    bool
	skip_type_scopes bool // skip `<scope>.<Type>` scopes (the ones containing e.g. struct fields and methods)
	module_local     bool // stop *before* `global` for specific module scope lookups
	skip_fns         bool // skip fn declarations
}

pub fn (f &Facts) find_object(ident string, key ScopeKey, config FindConfig) (?types.Object, &Scope) {
	if key.scope_id.contains(w.c_scope_qualifier) {
		mod_scope_id := f.qualified_scope_id(key.scope_id) or { return none, unsafe { nil } }
		return f.find_object(ident, ScopeKey.from_id(mod_scope_id), FindConfig{
			...config
			module_local: true
		})
	}
	$if trace_find_ident ? {
		eprintln('> facts(find) locating "${ident}" from scope "${key.id()}"...')
		defer(fn) {
			opt := $res(0)
			if opt != none {
				scope := $res(1)
				eprintln('> facts(find) FOUND "${ident}" in scope "${scope.name}"')
			} else {
				eprintln('> facts(find) did not find "${ident}"')
			}
		}
	}
	full := key.scope_id
	mut end := full.len
	for end > 0 {
		id := unsafe { full.substr_unsafe(0, end) }
		mut last_start := 0
		for i := end - 1; i >= 0; i-- {
			if full[i] == `.` {
				last_start = i + 1
				break
			}
		}
		if config.skip_type_scopes && last_start > 0 && w.is_type_scope_ident_at(id, last_start) {
			end = last_start - 1
			continue
		}
		// NOTE: optimization for the common case. Check in-place so last segment is only built when needed...
		if w.is_type_ident_at(id, last_start) && !w.str_eq_at(id, last_start, ident) {
			type_ident := id[last_start..]
			s_id := if last_start > 0 {
				unsafe { full.substr_unsafe(0, last_start - 1) }
			} else {
				id
			}
			t, _ := f.find_type(type_ident, ScopeKey.from_id(s_id), config)
			if t != none {
				if t is types.Struct {
					// NOTE: `v -d trace_facts -d dump_source run cmd/wlang.v 'struct Struct{f1 int = 42}; fn (s Struct) m1() int { return s.f1 }; st :: Struct{}; st.f1; st.m1()'`
					mut ff := unsafe { f }
					if t.has_field(ident) {
						return types.Object(t.get_field_type(ident)), ff.scope(ScopeKey.from_id(id))
					}
					if struct_scope := f.scopes[id] {
						if m_obj := struct_scope.find(ident) {
							return m_obj, struct_scope
						}
					}
				} else if t is types.Union {
					mut ff := unsafe { f }
					if t.has_field(ident) {
						return types.Object(t.get_field_type(ident)), ff.scope(ScopeKey.from_id(id))
					}
					if union_scope := f.scopes[id] {
						if m_obj := union_scope.find(ident) {
							return m_obj, union_scope
						}
					}
				}
			}
		}
		if scope := f.scopes[id] {
			mut obj := ?types.Object(none)
			obj = scope.find(ident)
			if config.skip_fns {
				if o := obj {
					if o is types.Type {
						if o is types.FnType {
							obj = none
						}
					}
				}
			}
			if mut obj != none {
				if !config.refs {
					if obj is types.Var {
						var_obj := obj as types.Var
						if var_obj.type is types.TRef {
							tref := var_obj.type as types.TRef
							tref_refs := tref.refs
							t, _ := f.find_object_or_error(tref.ident, ScopeKey.from_id(tref.scope_id),
								config) or {
								panic('(${@FILE_LINE}) unknown find_object TRef: ${err.msg()}')
							}
							if t is types.Type {
								obj = types.Var{
									...var_obj
									type: t.with_refs(t.refs() + tref_refs)
								}
							} else if t is types.Var {
								if config.var_refs {
									obj = types.Var{
										...var_obj
										type: t.type.with_refs(t.type.refs() + tref_refs)
									}
								}
							}
						}
					}
				}
				return obj, scope
			}
		}
		// this scope level did not have `ident` - try further up
		if config.module_local {
			next_end := if last_start == 0 { 0 } else { last_start - 1 }
			mut has_dot := false
			for i := 0; i < next_end; i++ {
				if full[i] == `.` {
					has_dot = true
					break
				}
			}
			if !has_dot {
				// stop *before* `global` for specific module scope lookups
				return none, unsafe { nil }
			}
		}
		if last_start == 0 {
			break
		}
		end = last_start - 1
	}
	if config.module_scopes {
		// Search imported module scopes
		for mod_alias, _ in f.modules {
			mod_obj, mod_scope := f.find_object(ident, ScopeKey.from_id(w.c_global_ident + '.' +
				mod_alias))
			if mod_obj != none {
				return mod_obj, mod_scope
			}
		}
	}
	return none, unsafe { nil }
}

pub fn (f &Facts) find_object_or_error(ident string, key ScopeKey, config FindConfig) !(types.Object, &Scope) {
	obj_type, scope := f.find_object(ident, key, config)
	if obj_type == none {
		return error('(${@FILE_LINE}) could not find object identifier "${ident}" from scope id "${key.id()}"')
	} else {
		return obj_type, scope
	}
}

pub fn (f &Facts) find_var(ident string, key ScopeKey, config FindConfig) (?types.Var, &Scope) {
	obj_opt, scope := f.find_object(ident, key, config)

	if obj_opt != none {
		if obj_opt is types.Var {
			return obj_opt, scope
		}
	}
	return none, unsafe { nil }
}

pub fn (f &Facts) find_type(ident string, key ScopeKey, config FindConfig) (?types.Type, &Scope) {
	obj_opt, scope := f.find_object(ident, key, config)

	if obj_opt != none {
		if obj_opt is types.Type {
			return obj_opt, scope
		}
	}
	return none, unsafe { nil }
}

@[params]
pub struct ResolveTypeOptions {
pub:
	ptr          bool = true // unwrap Pointer types (`refs > 0` any leading `&<Type>`)
	alias        bool // follow `Alias.target_type` chains
	nested       bool // recurse into types than can contain return types, fields and/or methods
	nested_depth u8
}

const c_resolve_nested_max_depth = u8(16)

// resolve_type returns the `types.Type` of `type`.
pub fn (f &Facts) resolve_type(type types.Type, key ScopeKey, opts ResolveTypeOptions) types.Type {
	return f.resolve_resolved(f.resolve_tref(type, key), key, opts)
}

// resolve_resolved returns the `types.Type` of `resolved`, anticipating that `resolved` is already `resolve_tref`'ed.
fn (f &Facts) resolve_resolved(resolved types.Type, key ScopeKey, opts ResolveTypeOptions) types.Type {
	if opts.alias && resolved is types.Alias {
		alias_refs := resolved.refs
		aliased := f.resolve_type(resolved.target_type, key, opts)
		if alias_refs == 0 || opts.ptr {
			return aliased
		}
		return aliased.with_refs(aliased.refs() + alias_refs)
	}
	if opts.ptr && resolved.is_ref() {
		return f.resolve_type(resolved.with_refs(0), key, opts)
	}
	if opts.nested {
		return f.resolve_nested(resolved, key, opts)
	}
	return resolved
}

// NOTE: keep private - all type resolving should go through `resolve_type`.
fn (f &Facts) resolve_tref(type types.Type, key ScopeKey) types.Type {
	if type is types.TRef {
		lookup_key := if type.scope_id != '' { ScopeKey.from_id(type.scope_id) } else { key }
		resolved, _ := f.find_type(type.ident, lookup_key, skip_fns: true)
		if r_opt := resolved {
			return r_opt.with_refs(r_opt.refs() + type.refs)
		}
	}
	return type
}

fn (f &Facts) resolve_field_type(type types.Type, key ScopeKey, opts ResolveTypeOptions) types.Type {
	resolved := f.resolve_tref(type, key)
	// Guard against recursive pointer fields (e.g. `struct St { st &St }`)
	if resolved.is_ref() {
		return f.resolve_resolved(resolved, key, ptr: opts.ptr, alias: opts.alias)
	}
	return f.resolve_resolved(resolved, key, opts)
}

// NOTE: keep private - all type resolving should go through `resolve_type`.
fn (f &Facts) resolve_nested(t types.Type, key ScopeKey, opts ResolveTypeOptions) types.Type {
	// guard against self referencing types
	if opts.nested_depth >= c_resolve_nested_max_depth {
		return t
	}
	sub := ResolveTypeOptions{
		ptr:          opts.ptr
		alias:        opts.alias
		nested:       opts.nested
		nested_depth: opts.nested_depth + 1
	}
	match t {
		types.Struct {
			mut fields := []types.Field{cap: t.fields.len}
			for fld in t.fields {
				fields << types.Field{
					ident:        fld.ident
					type:         f.resolve_field_type(fld.type, key, sub)
					default_expr: fld.default_expr
				}
			}
			return types.Type(types.Struct{
				ident:      t.ident
				scope_id:   t.scope_id
				is_foreign: t.is_foreign
				fields:     fields
				refs:       t.refs
			})
		}
		types.Union {
			mut fields := []types.Field{cap: t.fields.len}
			for fld in t.fields {
				fields << types.Field{
					ident:        fld.ident
					type:         f.resolve_field_type(fld.type, key, sub)
					default_expr: fld.default_expr
				}
			}
			return types.Type(types.Union{
				ident:      t.ident
				scope_id:   t.scope_id
				is_foreign: t.is_foreign
				fields:     fields
				refs:       t.refs
			})
		}
		types.FnType {
			mut params := []types.Parameter{cap: t.params.len}
			for p in t.params {
				params << types.Parameter{
					ident:       p.ident
					type:        f.resolve_type(p.type, key, sub)
					is_variadic: p.is_variadic
				}
			}
			rt := if rt_inner := t.return_type.get() {
				?types.Type(f.resolve_type(rt_inner, key, sub))
			} else {
				?types.Type(none)
			}
			return types.Type(types.FnType{
				params:      params
				return_type: types.opt_type(rt)
				foreign:     t.foreign
				refs:        t.refs
			})
		}
		types.Array {
			return types.Type(types.Array{
				value_type: f.resolve_type(t.value_type, key, sub)
				refs:       t.refs
			})
		}
		types.FixedArray {
			return types.Type(types.FixedArray{
				value_type: f.resolve_type(t.value_type, key, sub)
				len:        t.len
				len_expr:   t.len_expr
				refs:       t.refs
			})
		}
		types.Map {
			return types.Type(types.Map{
				key_type:   f.resolve_type(t.key_type, key, sub)
				value_type: f.resolve_type(t.value_type, key, sub)
				refs:       t.refs
			})
		}
		else {
			return t
		}
	}
}

pub fn (f &Facts) find_type_or_error(ident string, key ScopeKey, config FindConfig) !(types.Type, &Scope) {
	obj_type, scope := f.find_type(ident, key, config)
	if obj_type == none {
		return error('(${@FILE_LINE}) could not find type identifier "${ident}" from scope id "${key.id()}"')
	} else {
		return obj_type, scope
	}
}

// scope_id_of returns the scope_id of the nested scope owned by `t` (where e.g. methods live) or `none` `t` has no associated scope.
pub fn (f &Facts) scope_id_of(t types.Type, from_key ScopeKey) ?string {
	if t.is_ref() {
		base := t.with_refs(0)
		if base is types.Primitive || base is types.Void {
			return join_scope_id(w.c_global_ident, t.ident(ptr: true))
		}
		return f.scope_id_of(t.with_refs(0), from_key)
	}
	if t is types.TRef {
		return join_scope_id(t.scope_id, t.ident)
	}
	builtin_ident := match t {
		types.Array { w.c_builtin_array_ident }
		types.Map { w.c_builtin_map_ident }
		types.String { w.c_builtin_string_ident }
		types.Rune { w.c_builtin_rune_ident }
		else { '' }
	}
	if builtin_ident != '' {
		_, builtin_scope := f.find_type_or_error(builtin_ident, ScopeKey.from_id(w.c_global_ident)) or {
			return none
		}
		return join_scope_id(builtin_scope.name, builtin_ident)
	}

	if t is types.Struct {
		if t.scope_id != '' {
			return join_scope_id(t.scope_id, t.ident())
		}
	} else if t is types.Union {
		if t.scope_id != '' {
			return join_scope_id(t.scope_id, t.ident())
		}
	} else if t is types.Enum {
		if t.scope_id != '' {
			return join_scope_id(t.scope_id, t.ident())
		}
	}
	match t {
		types.Struct, types.Union, types.Enum, types.Alias {
			ident := t.ident()
			found, found_scope := f.find_type(ident, from_key, skip_fns: true)
			if found != none {
				return join_scope_id(found_scope.name, ident)
			}
			// Type isn't directly visible from `from_key` (e.g. imported under an
			// alias as `mod.Type`). Walk imported module scopes and return the first match.
			for mod_alias, _ in f.modules {
				mod_scope_id := join_scope_id(w.c_global_ident, mod_alias)
				_, type_scope := f.find_type_or_error(ident, ScopeKey.from_id(mod_scope_id)) or {
					continue
				}
				return join_scope_id(type_scope.name, ident)
			}
			return none
		}
		types.Primitive {
			// Primitive method scopes live under `global.<prim>`. The compiler also
			// looks them up there (see vm/compiler_expr.v `obj_type is types.Primitive`).
			return join_scope_id(w.c_global_ident, t.ident())
		}
		else {
			return none
		}
	}
}

pub struct MemberInfo {
pub:
	kind            w.MemberKind
	type_scope_id   string
	method_scope_id string
	via_alias       bool
}

// resolve_member resolves `member` on `recv`.
// Lookups is done so the receiver's own scope is checked first, then if it is an alias check the alias' scope.
pub fn (f &Facts) resolve_member(recv types.Type, member string, key ScopeKey) ?MemberInfo {
	// Receiver scope
	if info := f.try_resolve_member_at(recv, member, key, false) {
		return info
	}
	// Alias scope
	unwrapped := f.resolve_type(recv, key, alias: true)
	if recv.ident() != unwrapped.ident() {
		if info := f.try_resolve_member_at(unwrapped, member, key, true) {
			return info
		}
	}
	return none
}

// try_resolve_member_at tries to resolve `member` directly in `t`'s own scope
fn (f &Facts) try_resolve_member_at(t types.Type, member string, key ScopeKey, via_alias bool) ?MemberInfo {
	if t is types.Array {
		array_t, scope := f.find_type(w.c_builtin_array_ident, ScopeKey.from_id(w.c_global_ident))
		if scope != unsafe { nil } {
			builtin_scope_id := '${scope.name}.${w.c_builtin_array_ident}'
			if at := array_t {
				if at is types.Struct && at.has_field(member) {
					return MemberInfo{
						kind:          .field
						type_scope_id: builtin_scope_id
						via_alias:     via_alias
					}
				}
			}
			if method_scope := f.scopes[builtin_scope_id] {
				if method_scope.find(member) != none {
					return MemberInfo{
						kind:            .method
						type_scope_id:   builtin_scope_id
						method_scope_id: '${builtin_scope_id}.${member}'
						via_alias:       via_alias
					}
				}
			}
		}
		return none
	}
	type_scope_id := f.scope_id_of(t, key) or { return none }
	match t {
		types.Struct {
			if t.has_field(member) {
				return MemberInfo{
					kind:          .field
					type_scope_id: type_scope_id
					via_alias:     via_alias
				}
			}
		}
		types.Union {
			if t.has_field(member) {
				return MemberInfo{
					kind:          .field
					type_scope_id: type_scope_id
					via_alias:     via_alias
				}
			}
		}
		types.Alias {}
		types.Primitive, types.Map {
			return none
		}
		else {
			// NOTE: keep to make sure it is only types that can have methods/fields that come through here
			panic('(${@FILE_LINE}) unexpected type in match for "${t.debug()}')
		}
	}
	scope := f.scopes[type_scope_id] or { return none }
	obj := scope.find(member) or { return none }
	if obj.type() is types.FnType {
		return MemberInfo{
			kind:            .method
			type_scope_id:   type_scope_id
			method_scope_id: '${type_scope_id}.${member}'
			via_alias:       via_alias
		}
	}
	return MemberInfo{
		kind:          .field
		type_scope_id: type_scope_id
		via_alias:     via_alias
	}
}

// scope_id_of_outside_method returns the scope id of `method` declared on (receiver) type `type_ident`, `none` otherwise.
// NOTE: A method on a builtin or `$import` lives at `<declared scope>.<Type>`, not `<type scope>.<Type>`, so we look it up from *call scope* and up
pub fn (f &Facts) scope_id_of_outside_method(call_key ScopeKey, type_ident string, method string) ?string {
	suffix := '.${type_ident}'
	mut k := call_key
	for {
		candidate := '${k.id()}${suffix}'
		if scope := f.scopes[candidate] {
			if scope.find(method) != none {
				return candidate
			}
		}
		if k.last_start() == 0 {
			break
		}
		k.drop_last()
	}
	for alias in f.all_imports {
		candidate := '${w.c_global_ident}.${alias}${suffix}'
		if scope := f.scopes[candidate] {
			if scope.find(method) != none {
				return candidate
			}
		}
	}
	return none
}

// scope_id_of_user_array_method returns the scope id of where `method` is declared, `none` otherwise.
// NOTE: User methods live at `<scope>.[]Type`. builtin `array` struct methods live at `<scope>.array`.
pub fn (f &Facts) scope_id_of_user_array_method(call_key ScopeKey, arr_ident string, method string) ?string {
	suffix := '.${arr_ident}'
	mut k := call_key
	for {
		candidate := '${k.id()}${suffix}'
		if scope := f.scopes[candidate] {
			if scope.find(method) != none {
				return '${candidate}.${method}'
			}
		}
		if k.last_start() == 0 {
			break
		}
		k.drop_last()
	}
	for alias in f.all_imports {
		candidate := '${w.c_global_ident}.${alias}${suffix}'
		if scope := f.scopes[candidate] {
			if scope.find(method) != none {
				return '${candidate}.${method}'
			}
		}
	}
	return none
}

// scope_id_of_user_map_method returns the scope id of where `method` is declared, `none` otherwise.
// NOTE: User methods live at `<scope>.#[K]V`. builtin `map` struct methods live at `<scope>.map`.
pub fn (f &Facts) scope_id_of_user_map_method(call_key ScopeKey, map_ident string, method string) ?string {
	suffix := '.${map_ident}'
	mut k := call_key
	for {
		candidate := '${k.id()}${suffix}'
		if scope := f.scopes[candidate] {
			if scope.find(method) != none {
				return '${candidate}.${method}'
			}
		}
		if k.last_start() == 0 {
			break
		}
		k.drop_last()
	}
	for alias in f.all_imports {
		candidate := '${w.c_global_ident}.${alias}${suffix}'
		if scope := f.scopes[candidate] {
			if scope.find(method) != none {
				return '${candidate}.${method}'
			}
		}
	}
	return none
}

// module_ast_of returns the AST of the module `alias` in scope `key`.
pub fn (f &Facts) module_ast_of(alias string, key ScopeKey) ?ast.AST {
	return f.modules[f.module_key_of(alias, key)?] or { none }
}

// is_module_ident returns `true` if `alias` is a module identifier in scope `key`.
pub fn (f &Facts) is_module_ident(alias string, key ScopeKey) bool {
	return f.module_key_of(alias, key) != none
}

pub fn (f &Facts) module_key_of(alias string, key ScopeKey) ?string {
	full := key.scope_id.all_before(w.c_scope_qualifier)
	mut end := full.len
	for end > 0 {
		if scope := f.scopes[full[..end]] {
			if obj := scope.objects[alias] {
				if obj is types.Var {
					return none
				}
			}
			if mod_key := scope.imports[alias] {
				return mod_key
			}
		}
		end = full[..end].last_index_u8(`.`)
	}
	if alias in f.modules {
		return alias
	}
	return none
}

pub fn (f &Facts) qualified_scope_id(scope_id string) ?string {
	return f.module_ast_of(scope_id.all_after(w.c_scope_qualifier), ScopeKey.from_id(scope_id.all_before(w.c_scope_qualifier)))?.scope_id
}

// add_module_alias adds the `$import` alias `alias` of the module `mod_key` to the scope `scope_id`.
pub fn (mut f Facts) add_module_alias(scope_id string, alias string, mod_key string) {
	mut scope := f.scope(ScopeKey.from_id(scope_id))
	scope.imports[alias] = mod_key
}

// is_ident_a_variable returns `true` if `ident` is a variable in scope `key`.
pub fn (f &Facts) is_ident_a_variable(ident string, key ScopeKey) bool {
	var_opt, _ := f.find_var(ident, key, refs: true)
	return var_opt != none
}

pub fn (f &Facts) find_var_or_error(ident string, key ScopeKey, config FindConfig) !(types.Var, &Scope) {
	obj_var, scope := f.find_var(ident, key, config)
	if obj_var == none {
		return error('(${@FILE_LINE}) could not find var identifier "${ident}" from scope id "${key.id()}"')
	} else {
		return obj_var, scope
	}
}

// module_alias_for returns the module alias whose AST has scope id `ast_scope_id`.
pub fn (f &Facts) module_alias_for(ast_scope_id string) ?string {
	for alias, mod_ast in f.modules {
		if mod_ast.scope_id == ast_scope_id {
			return alias
		}
	}
	return none
}

pub fn (mut f Facts) module_key(mod string) {
	id := f.key.scope_id
	i1 := f.key.nth_dot(1)
	assert i1 >= 0
	i2 := f.key.nth_dot(2)
	f.key.scope_id = if i2 < 0 { '${id[..i1]}.${mod}' } else { '${id[..i1]}.${mod}${id[i2..]}' }
}

pub fn (mut f Facts) default_key() {
	f.key = c_default_key
}

@[params]
pub struct ScopeKeyResetOptions {
pub:
	counts bool
}

@[params]
pub struct PassResetOptions {
pub:
	key        ?ScopeKey
	key_counts bool
}

pub fn (mut f Facts) reset_key(reset_options ScopeKeyResetOptions) {
	assert f.key.scope_id.len > 0
	f.key.trim(2)
	if reset_options.counts {
		f.key.anon_scopes = 0
		f.key.for_scopes = 0
	}
}

pub fn (mut f Facts) reset_for_pass(reset_options PassResetOptions) {
	if scope_key := reset_options.key {
		anon_scopes := f.key.anon_scopes
		for_scopes := f.key.for_scopes
		f.key = scope_key
		if !reset_options.key_counts {
			f.key.anon_scopes = anon_scopes
			f.key.for_scopes = for_scopes
		}
	} else {
		f.reset_key(counts: true)
	}
	f.solver.reset()
	f.access_table.free_tables()
	f.access_table = map[string]&AccessTable{}
}

pub fn (mut f Facts) mark(node ast.ScopeNode, mark Mark) {
	match node {
		ast.Expr {
			match node {
				ast.FnExpr {
					scope_id := node.scope_id()
					match mark {
						.used {}
						.unused {
							if node.is_method {
								$if trace_facts ? {
									call_type := node.call_type()
									eprintln('> facts(mark:${mark}) ${call_type} "${scope_id}"')
								}
								// NOTE: if the unused function is a struct method we remove it from the struct scope
								mut skey := ScopeKey.from_id(scope_id)
								skey.pop() // method ident
								struct_ident := skey.pop()
								struct_scope_id := '${skey.id()}.${struct_ident}'
								if mut struct_scope := f.scopes[struct_scope_id] {
									struct_scope.objects.delete(node.ident)
								}
								f.scopes.delete(scope_id)
							}
						}
					}
				}
				else {
					panic('(${@FILE_LINE}) unsupported expression type ${node.type_name()} for marking')
				}
			}
		}
		else {
			panic('(${@FILE_LINE}) unsupported node type ${node.type_name()} for marking')
		}
	}
}

pub fn (mut f Facts) scope_enter(node ast.ScopeNode) {
	match node {
		ast.Stmt {
			match node {
				ast.BlockStmt {
					if node.is_scoped {
						f.key.anon_scopes++
						f.key.add('#${f.key.anon_scopes}')
					}
				}
				ast.ForStmt {
					f.key.for_scopes++
					f.key.add('for#${f.key.for_scopes}')
				}
				else {}
			}
		}
		ast.Expr {
			match node {
				ast.FnExpr {
					if receiver := node.receiver() {
						// NOTE: should match `FnExpr.scope_type_key()`
						f.key.add(receiver.type.method_receiver_ident())
					}
					f.key.add(node.ident)
				}
				else {}
			}
		}
	}
}

pub fn (mut f Facts) scope_leave(node ast.ScopeNode) {
	match node {
		ast.Stmt {
			match node {
				ast.BlockStmt {
					if node.is_scoped {
						f.key.pop()
					}
				}
				ast.ForStmt {
					f.key.pop()
				}
				else {}
			}
		}
		ast.Expr {
			match node {
				ast.FnExpr {
					if node.is_method {
						f.key.pop()
					}
					f.key.pop()
				}
				else {}
			}
		}
	}
}

// TODO: this should maybe return a more "juicy" struct with various info so the caller can choose in more
// detail what/how to show the various info coming from the type system. E.g. the struct name
// if MemberExpr left side is a struct etc...
pub fn (f &Facts) call_expr_fn_name(code_ast &ast.AST, expr ast.CallExpr) string {
	callee := code_ast.expr(expr.callee)
	return match callee {
		ast.IdentExpr {
			callee.value
		}
		ast.MemberExpr {
			callee.ident
		}
		else {
			'<unknown>'
		}
	}
}

@[params]
pub struct MergeConfig {
pub:
	add_stats bool = true
}

pub struct ModuleFacts {
pub mut:
	scopes        []Scope
	solver        map[string][]string
	modules       map[string]ast.AST
	ast_stats     map[string]Stats
	stats         Stats
	code          Code
	c_flags       []CFlag
	all_imports   []string
	inputs        []w.Input
	module_scopes map[string][]string
}

pub fn (f &Facts) module_facts(parent &Facts, alias string) ModuleFacts {
	mut d := ModuleFacts{
		solver:      f.solver.graph()
		stats:       f.stats
		code:        f.code
		c_flags:     f.c_flags.clone()
		all_imports: f.all_imports.clone()
	}
	for scope_id, scope in f.scopes {
		if scope_id !in f.transferred {
			d.scopes << *scope
		}
	}
	for mod_alias, mod_ast in f.modules {
		if mod_alias == alias {
			continue
		}
		if parent_ast := parent.modules[mod_alias] {
			// an empty AST does not replace a module (it may be all templates)
			if mod_ast.body.len == 0 || same_ast(parent_ast, mod_ast) {
				continue
			}
		}
		d.modules[mod_alias] = mod_ast
	}
	for mod_alias, mod_stats in f.ast_stats {
		if mod_alias == alias {
			continue
		}
		if parent_stats := parent.ast_stats[mod_alias] {
			if parent_stats == mod_stats {
				continue
			}
		}
		d.ast_stats[mod_alias] = mod_stats
	}
	for i in parent.inputs.len .. f.inputs.len {
		d.inputs << f.inputs[i]
	}
	for mod_alias, scope_ids in f.module_scopes {
		if mod_alias !in parent.module_scopes {
			d.module_scopes[mod_alias] = scope_ids
		}
	}
	return d
}

fn same_ast(a ast.AST, b ast.AST) bool {
	return a.exprs.data == b.exprs.data && a.exprs.len == b.exprs.len
		&& a.stmts.data == b.stmts.data && a.stmts.len == b.stmts.len && a.body.data == b.body.data
		&& a.body.len == b.body.len
}

pub fn (mut f Facts) apply_module_import(d ModuleFacts, alias string) ! {
	for scope in d.scopes {
		// global.builtin top-level objects to global
		if scope.name == w.c_builtin_scope {
			mut global_scope := f.scope(ScopeKey.from_id(w.c_global_ident))
			global_scope.merge(&scope)!
			continue
		}
		if scope.name.starts_with(c_builtin_scope_sub) {
			continue
		}
		if scope.name == w.c_global_ident {
			// shared by all
			mut global_scope := f.scope(ScopeKey.from_id(w.c_global_ident))
			global_scope.merge(&scope)!
			continue
		}

		f.scopes[scope.name] = &Scope{
			...scope
		}
	}
	for id, dependencies in d.solver {
		f.solver.add_once(id, dependencies)
	}
	mut nested := map[string]bool{}
	for mod_alias, scope_ids in d.module_scopes {
		f.module_scopes[mod_alias] = scope_ids
		for scope_id in scope_ids {
			nested[scope_id] = true
		}
	}
	mut own := []string{cap: d.scopes.len}
	for scope in d.scopes {
		if scope.name !in nested {
			own << scope.name
		}
	}
	f.module_scopes[alias] = own
	for mod_alias, mod_ast in d.modules {
		f.modules[mod_alias] = mod_ast
	}
	f.code.merge(d.code)
	for mod_alias, mod_stats in d.ast_stats {
		f.ast_stats[mod_alias] = mod_stats
	}
	if alias !in f.ast_stats {
		f.ast_stats[alias] = d.stats
	}
	for cf in d.c_flags {
		if cf !in f.c_flags {
			f.c_flags << cf
		}
	}
	for imported in d.all_imports {
		if imported !in f.all_imports {
			f.all_imports << imported
		}
	}
	f.inputs << d.inputs
}

pub fn (mut f Facts) merge(src &Facts, config MergeConfig) ! {
	for src_scope_id, src_scope in src.scopes {
		// Redirect global.builtin top-level objects into global so builtin symbols
		// (sleep, alloc, exit, ...) are found by the normal scope-chain walk.
		if src_scope_id == w.c_builtin_scope {
			mut global_scope := f.scope(ScopeKey.from_id(w.c_global_ident))
			global_scope.merge(src_scope)!
			continue
		}
		if src_scope_id.starts_with(c_builtin_scope_sub) {
			continue
		}
		if mut dst_scope := f.scopes[src_scope_id] {
			$if trace_facts ? {
				eprintln('> facts(${@FN}) "${dst_scope.name}" into "${src_scope_id}"')
			}
			assert dst_scope.name == src_scope_id
			dst_scope.merge(src_scope)!
		} else {
			$if trace_facts ? {
				eprintln('> facts(${@FN}) adding new scope "${src_scope_id}"')
			}
			f.scopes[src_scope_id] = src_scope
		}
	}

	$if trace_facts ? {
		eprintln('> facts(${@FN}) solver')
	}
	f.solver.merge(src.solver)!

	for src_scope_id, src_mod in src.modules {
		if src_scope_id !in f.modules {
			$if trace_facts ? {
				eprintln('> facts(${@FN}) module "${src_scope_id}"')
			}
			f.modules[src_scope_id] = src_mod
		}
	}

	f.code.merge(src.code)

	if config.add_stats {
		f.stats.add(src.stats)
	}
	for alias, src_ast_stats in src.ast_stats {
		if alias !in f.ast_stats {
			f.ast_stats[alias] = src_ast_stats
		}
	}

	for cf in src.c_flags {
		if cf !in f.c_flags {
			f.c_flags << cf
		}
	}

	for alias in src.all_imports {
		if alias !in f.all_imports {
			f.all_imports << alias
		}
	}

	// the inputs `src` registered after it copied `f`'s, e.g. a file a module `$load`s
	for i in f.inputs.len .. src.inputs.len {
		f.inputs << src.inputs[i]
	}

	// TODO: other fields?
	// key          ScopeKey = c_default_key
	// stats        Stats
	// scopes       map[string]&Scope
	// modules      map[string]ast.AST
}

pub fn (mut f Facts) init_builtin_types() ! {
	if w.c_builtin_ident !in f.all_imports {
		f.all_imports << w.c_builtin_ident
	}
	mut global_scope := f.scope(ScopeKey.from_id(w.c_global_ident))

	// NOTE: builtin complex types like `context`, `array` or `string` is not pre-registered here
	// they are defined as a builtin structs in modules/builtin/*.
	// Type annotations are handled by the short-circuit in parser/types.v.

	global_scope.insert('bool', types.primitive(.bool).as_type())!
	global_scope.insert('i8', types.primitive(.i8).as_type())!
	global_scope.insert('i16', types.primitive(.i16).as_type())!
	global_scope.insert('i32', types.primitive(.i32).as_type())!
	global_scope.insert('int', types.primitive(.int).as_type())!
	global_scope.insert('i64', types.primitive(.i64).as_type())!
	global_scope.insert('u8', types.primitive(.u8).as_type())!
	global_scope.insert('u16', types.primitive(.u16).as_type())!
	global_scope.insert('u32', types.primitive(.u32).as_type())!
	global_scope.insert('u64', types.primitive(.u64).as_type())!
	global_scope.insert('f32', types.primitive(.f32).as_type())!
	global_scope.insert('f64', types.primitive(.f64).as_type())!
	global_scope.insert('isize', types.primitive(.isize).as_type())!
	global_scope.insert('usize', types.primitive(.usize).as_type())!
	global_scope.insert('char', types.primitive(.char).as_type())!

	// `void` is special in that it should ONLY occur together with `&` for `&void` void pointers.
	global_scope.insert(w.c_builtin_void_ident, types.c_type_void)!
	global_scope.insert('nil', types.c_type_nil)!

	// global_scope.insert('none',   types.primitive(_).as_type())!
	// global_scope.insert('rune',   types.primitive(_).as_type())!
	// global_scope.insert('chan',   types.primitive(_).as_type())!
	// global_scope.insert('thread', types.primitive(_).as_type())!
}
