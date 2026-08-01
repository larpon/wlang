// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module facts

import os
import w
import w.ast
import w.dag
import w.types

pub const c_default_key = ScopeKey{
	s: [w.c_global_ident, w.c_main_fn_ident]
}

pub enum Mark {
	used
	unused
}

pub struct Code {
pub mut:
	has_fn_main bool
	has_context bool
	has_spawn   bool // `true` if `spawn` or `thread` is parsed
}

pub fn (mut c Code) merge(src Code) {
	c.has_fn_main = c.has_fn_main || src.has_fn_main
	c.has_context = c.has_context || src.has_context
	c.has_spawn = c.has_spawn || src.has_spawn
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
	key         ScopeKey = c_default_key
	code        Code
	stats       Stats // active stats for the *current* parsed/finalized AST
	ast_stats   map[string]Stats
	all_imports []string // TODO: seems like facts.modules is starting to be more reliable source of truth? Remove this ...
	scopes      map[string]&Scope
	modules     map[string]ast.AST
	defines     map[string]string // `-d flag_name` / `-d flag_name=value` compile-time defines
	c_flags     []CFlag           // flags passed to the C backend

	// TODO: used by VM compiler instances... should they live here?
	access_table           map[string]AccessTable // key = AST.scope_id
	vm_struct_method_index map[string]int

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
		sc.typeof_expr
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
	ident_type, _ := f.find_type_or_error(a.target_scope_id.all_after_last('.'), ScopeKey.from_id(a.target_scope_id)) or {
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

// record_c_flag records a single entry of a `$c <lib> { ... }` block.
pub fn (mut f Facts) record_c_flag(kind CFlagKind, lib string, text string) {
	if kind == .line && !text.starts_with('#') {
		panic('(${@FILE_LINE}) a `\$c` raw C line must start with `#`, got `${text}`')
	}
	resolved := text.replace('@code.root', f.code_root())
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
	s []string // TODO: fixed size for speed at some point??
	//
	anon_scopes u32
	for_scopes  u32
}

pub fn ScopeKey.default() ScopeKey {
	return c_default_key
}

pub fn ScopeKey.from_id(string_with_dots string) ScopeKey {
	assert !string_with_dots.starts_with('.')
	assert string_with_dots != ''
	return ScopeKey{
		s: string_with_dots.split('.')
	}
}

pub fn (mut k ScopeKey) len() int {
	return k.s.len
}

pub fn (mut k ScopeKey) pop() string {
	assert k.s.len > 0
	return k.s.pop()
}

pub fn (mut k ScopeKey) add(s string) {
	k.s << s
}

pub fn (k &ScopeKey) id() string {
	return k.s.join('.')
}

pub fn (k &ScopeKey) top_level_id() string {
	return if k.s.len > 3 {
		'${k.s[0]}.${k.s[1]}.${k.s[2]}'
	} else {
		k.id()
	}
}

pub fn (k &ScopeKey) module_id() string {
	if k.s.len == 0 {
		panic('(${@FILE_LINE}) can not get cur_module_id...')
	} else if k.s.len == 1 {
		return '${k.s[0]}'
	}
	return '${k.s[0]}.${k.s[1]}'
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
		f.defines.free()
		f.access_table.free()
		f.vm_struct_method_index.free()
		f.inputs.free()
		free(f)
	}
}

pub fn (mut f Facts) scope(key ScopeKey) &Scope {
	k := key.id()
	return f.scopes[k] or {
		s := Scope.new(k)
		f.scopes[k] = s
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
}

pub fn (f &Facts) find_object(ident string, key ScopeKey, config FindConfig) (?types.Object, &Scope) {
	if key.s.len == 0 {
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
	mut k := key
	id := k.id()
	k_len := k.len()
	$if trace_find_ident ? {
		eprintln('> facts(find) locating "${ident}" from scope "${id}"...')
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
	if config.skip_type_scopes && k_len > 1 && w.is_type_scope_ident(k.s[k_len - 1]) {
		k.pop()
		return f.find_object(ident, k, config)
	}
	if k_len > 0 {
		end := k.s[k_len - 1]
		if end != ident && end.len > 0 && w.is_type_ident(end) {
			s_id := id.all_before_last('.')
			t, _ := f.find_type(end, ScopeKey.from_id(s_id), config)
			if t != none {
				if t is types.Struct {
					// NOTE: `v -d trace_facts -d dump_source run cmd/wlang.v 'struct Struct{f1 int = 42}; fn (s Struct) m1() int { return s.f1 }; st :: Struct{}; st.f1; st.m1()'`
					mut ff := unsafe { f }
					if t.has_field(ident) {
						$if trace_find_ident ? {
							eprintln('> facts(find) found "${ident}" in scope "${key.id()}" (member field)')
						}
						return types.Object(t.get_field_type(ident)), ff.scope(ScopeKey.from_id(id))
					}
					if struct_scope := f.scopes[id] {
						if m_obj := struct_scope.find(ident) {
							$if trace_find_ident ? {
								eprintln('> facts(find) found "${ident}" in scope "${id}" (member method)')
							}
							return m_obj, struct_scope
						}
					}
				} else if t is types.Union {
					mut ff := unsafe { f }
					if t.has_field(ident) {
						$if trace_find_ident ? {
							eprintln('> facts(find) found "${ident}" in scope "${key.id()}" (union member field)')
						}
						return types.Object(t.get_field_type(ident)), ff.scope(ScopeKey.from_id(id))
					}
					if union_scope := f.scopes[id] {
						if m_obj := union_scope.find(ident) {
							$if trace_find_ident ? {
								eprintln('> facts(find) found "${ident}" in scope "${id}" (union member method)')
							}
							return m_obj, union_scope
						}
					}
				}
			}
		}
	}
	mut scope := f.scopes[id] or {
		if k_len > 0 {
			k.pop()
			$if trace_find_ident ? {
				eprintln('> facts(find) scope "${id}" does not exist, trying further up in "${k.id()}"')
			}
			return f.find_object(ident, k, config)
		}
		// eprintln('> facts scope found nothing for "${ident}"')
		return none, unsafe { nil }
	}
	mut obj := ?types.Object(none)

	obj = scope.find(ident)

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
	} else {
		if k_len > 0 {
			k.pop()
			$if trace_find_ident ? {
				eprintln('> facts(find) scope "${id}" did not have "${ident}", trying further up in "${k.id()}"')
			}
			// dump('${f.scopes.keys()}')
			return f.find_object(ident, k, config)
		}
	}
	// eprintln('> facts(find) found "${ident}" in scope "${key.id()}"')
	return obj, scope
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
	resolved := f.resolve_tref(type, key)
	if opts.alias && resolved is types.Alias {
		return f.resolve_type(resolved.target_type, key, opts)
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
		if r_opt, _ := f.find_type_or_error(type.ident, lookup_key) {
			return r_opt.with_refs(r_opt.refs() + type.refs)
		}
	}
	return type
}

fn (f &Facts) resolve_field_type(type types.Type, key ScopeKey, opts ResolveTypeOptions) types.Type {
	// Guard against recursive pointer fields (e.g. `struct St { st &St }`)
	if f.resolve_tref(type, key).is_ref() {
		return f.resolve_type(type, key, ptr: opts.ptr, alias: opts.alias)
	}
	return f.resolve_type(type, key, opts)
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
				ident:    t.ident
				scope_id: t.scope_id
				fields:   fields
				refs:     t.refs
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
				ident:    t.ident
				scope_id: t.scope_id
				fields:   fields
				refs:     t.refs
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
			rt := if rt_inner := t.return_type {
				?types.Type(f.resolve_type(rt_inner, key, sub))
			} else {
				?types.Type(none)
			}
			return types.Type(types.FnType{
				params:      params
				return_type: rt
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
			return '${w.c_global_ident}.${t.ident(ptr: true)}'
		}
		return f.scope_id_of(t.with_refs(0), from_key)
	}
	if t is types.TRef {
		return '${t.scope_id}.${t.ident}'
	}
	builtin_ident := match t {
		types.Array { w.c_builtin_array_ident }
		types.Map { w.c_builtin_map_ident }
		types.String { w.c_builtin_string_ident }
		types.Rune { w.c_builtin_rune_ident }
		else { '' }
	}
	if builtin_ident != '' {
		_, builtin_scope := f.find_type_or_error(builtin_ident, from_key) or { return none }
		return '${builtin_scope.name}.${builtin_ident}'
	}
	match t {
		types.Struct, types.Union, types.Enum, types.Alias {
			ident := t.ident()
			if _, type_scope := f.find_type_or_error(ident, from_key) {
				return '${type_scope.name}.${ident}'
			}
			// Type isn't directly visible from `from_key` (e.g. imported under an
			// alias as `mod.Type`). Walk imported module scopes and return the first match.
			for mod_alias, _ in f.modules {
				mod_scope_id := '${w.c_global_ident}.${mod_alias}'
				_, type_scope := f.find_type_or_error(ident, ScopeKey.from_id(mod_scope_id)) or {
					continue
				}
				return '${type_scope.name}.${ident}'
			}
			return none
		}
		types.Primitive {
			// Primitive method scopes live under `global.<prim>`. The compiler also
			// looks them up there (see vm/compiler_expr.v `obj_type is types.Primitive`).
			return '${w.c_global_ident}.${t.ident()}'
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
		array_t, scope := f.find_type(w.c_builtin_array_ident, key)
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
		if k.s.len <= 1 {
			break
		}
		k.pop()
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
		if k.s.len <= 1 {
			break
		}
		k.pop()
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

pub fn (f &Facts) find_user_array_method_global_index(call_key ScopeKey, arr_ident string, method string) ?int {
	suffix := '.${arr_ident}.${method}'
	mut k := call_key
	for {
		candidate := '${k.id()}${suffix}'
		if slot := f.vm_struct_method_index[candidate] {
			return slot
		}
		if k.s.len <= 1 {
			break
		}
		k.pop()
	}
	for alias in f.all_imports {
		if slot := f.vm_struct_method_index['${w.c_global_ident}.${alias}${suffix}'] {
			return slot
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
		if k.s.len <= 1 {
			break
		}
		k.pop()
	}
	return none
}

pub fn (f &Facts) find_user_map_method_global_index(call_key ScopeKey, map_ident string, method string) ?int {
	suffix := '.${map_ident}.${method}'
	mut k := call_key
	for {
		candidate := '${k.id()}${suffix}'
		if slot := f.vm_struct_method_index[candidate] {
			return slot
		}
		if k.s.len <= 1 {
			break
		}
		k.pop()
	}
	return none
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
	f.key.s.delete(1)
	f.key.s.insert(1, mod)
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
	assert f.key.s.len >= 1
	if f.key.s.len > 2 {
		f.key.s.trim(2)
	}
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
	f.access_table.free()
	f.access_table = map[string]AccessTable{}
	f.vm_struct_method_index = map[string]int{}
}

pub fn (mut f Facts) vm_struct_method_index_set(key string, index int) {
	f.vm_struct_method_index[key] = index
}

pub fn (f &Facts) vm_struct_method_index_get(key string) int {
	return f.vm_struct_method_index[key] or {
		panic('(${@FILE_LINE}) vm_struct_method_index: no slot for "${key}"')
	}
}

// NOTE: ONLY meant to be used in tests!
pub fn (f &Facts) vm_struct_method_index_get_opt(key string) ?int {
	return f.vm_struct_method_index[key] or { return none }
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

pub fn (mut f Facts) merge(src &Facts, config MergeConfig) ! {
	for src_scope_id, src_scope in src.scopes {
		// Redirect global.builtin top-level objects into global so builtin symbols
		// (sleep, alloc, exit, ...) are found by the normal scope-chain walk.
		if src_scope_id == w.c_builtin_scope {
			mut global_scope := f.scope(ScopeKey.from_id(w.c_global_ident))
			global_scope.merge(src_scope)!
			continue
		}
		if src_scope_id.starts_with(w.c_builtin_scope + '.') {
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

	// TODO: other fields?
	// inputs []w.Input
	// key          ScopeKey = c_default_key
	// stats        Stats
	// scopes       map[string]&Scope
	// modules      map[string]ast.AST
	//
	// vm_struct_method_index map[string]int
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
