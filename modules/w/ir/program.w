// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.types

pub alias ExternResolver = fn (g &IRGen, sym string, foreign types.Foreign) u64

pub alias StubMaker = fn (g &IRGen, env int, code int) int

// StubFreer frees the env of the closure stub of fn value `f` and makes calls of `f` call the fn value `trap`.
// NOTE: StubFreer should never touch ordinary functions or methods
pub alias StubFreer = fn (g &IRGen, f int, trap int)

// ForeignVar is an `x :T: $foreign <lib> '<sym>'` C variable.
struct ForeignVar {
	addr      u64
	is_getter bool
	tid       types.TypeId
	sym       string
}

fn (g &IRGen) extern_addr(sym string, foreign types.Foreign) u64 {
	if addr := g.externs[sym] {
		return addr
	}
	addr := g.resolve_extern(g, sym, foreign)
	if addr != 0 {
		g.externs[sym.clone(g.al)] = addr
	}
	return addr
}

// shim returns the index of the W fn `<shim_prefix><sym>` that implements the C fn `sym` for the backend, or `-1`.
pub fn (g &IRGen) shim(sym string) int {
	if g.shim_prefix == '' {
		return -1
	}
	key := '${w.c_global_ident}.${g.shim_prefix}${sym}'@(g.al)
	if _ := g.resolver.find_fn_data(key) {
		return g.fn_entry(key)
	}
	return -1
}

// missing_symbol saves the error `msg` of the C symbol `sym` that is not found and returns `0`.
pub fn (g &IRGen) missing_symbol(sym string, msg string) u64 {
	g.externs[sym.clone(g.al)] = u64(0)
	g.missing_syms[sym.clone(g.al)] = msg
	return 0
}

// report_missing emits code that prints the error of the C symbol `sym` that is not found and exits.
fn (g &IRGen) report_missing(sym string) {
	msg := g.missing_syms[sym] or { 'C symbol `${sym}` not found'@(g.al) }
	g.write_string(2, g.string_const('${msg}\n'@(g.al)).reg)
	g.extern_call('exit', [g.f.iconst(1)], .none)
}

fn (g &IRGen) foreign_of(ident string, scope_id string) types.Foreign {
	obj := g.facts.find_object(ident, scope_id)
	if obj.found() {
		rec := g.facts.object_at(obj.si, obj.oi)
		if rec.foreign.lib != '' {
			return rec.foreign
		}
		if g.ts.kind_of(rec.tid) == .fn_type {
			return g.ts.get(rec.tid).data.fnt.foreign
		}
	}
	return types.Foreign{}
}

fn (g &IRGen) collect_foreign_vars() {
	saved := g.resolver.ai
	for idx, a in g.resolver.all_asts {
		g.resolver.set_ai(idx)
		for sid in a.body {
			st := a.stmt(sid)
			if st.kind != .decl || st.data.decl.foreign_lib == '' {
				continue
			}
			s := st.data.decl
			if s.value != ast.c_nothing && a.expr(s.value).kind == .fn_expr {
				continue
			}
			sym := if s.foreign_symbol != '' { s.foreign_symbol } else { s.ident }
			if s.ident in g.foreign_vars {
				continue
			}
			g.foreign_vars[s.ident] = ForeignVar{
				addr:      g.extern_addr(sym, g.foreign_of(s.ident, s.scope_id))
				is_getter: s.foreign_getter
				tid:       s.type_hint_tid
				sym:       sym
			}
		}
	}
	g.resolver.set_ai(saved)
}

// collect_globals gives the types of all globals to `cgen.Gen.infer`.
fn (g &IRGen) collect_globals() {
	saved := g.resolver.ai
	for idx, a in g.resolver.all_asts {
		g.resolver.set_ai(idx)
		for sid in a.body {
			st := a.stmt(sid)
			if st.kind != .decl || st.data.decl.foreign_lib != '' || st.data.decl.ident == w.c_ignore_ident {
				continue
			}
			s := st.data.decl
			if s.value != ast.c_nothing && a.expr(s.value).kind == .fn_expr {
				continue
			}
			name := g.resolver.global_c_names['${s.scope_id}.${s.ident}'@(g.al)] or { continue }
			g.resolver.cur_scope = s.scope_id
			t := g.resolver.decl_type(st)
			if g.ts.kind_of(t) == .ffi_lib || g.ts.is_unknown(t) {
				continue
			}
			g.resolver.global_types[name] = t
			g.global_offset(name, t)
		}
	}
	g.resolver.set_ai(saved)
}

fn (g &IRGen) global_init(st ast.Stmt) {
	s := st.data.decl
	if s.ident == w.c_ignore_ident {
		if s.value != ast.c_nothing {
			g.expr(s.value)
		}
		return
	}
	name := g.resolver.global_c_names['${s.scope_id}.${s.ident}'@(g.al)] or { return }
	g.resolver.cur_scope = s.scope_id
	t := g.resolver.decl_type(st)
	if g.ts.kind_of(t) == .ffi_lib {
		return
	}
	if s.value == ast.c_nothing {
		return
	}
	g.resolver.local_types.clear()
	g.resolver.ref_params.clear()
	addr := g.global_addr(name)
	v := g.expr_as(s.value, t)
	g.store_val(addr, 0, v, t)
}

fn is_global_decl(a &ast.Ast, st ast.Stmt) bool {
	if st.kind != .decl || st.data.decl.foreign_lib != '' {
		return false
	}
	if st.data.decl.value != ast.c_nothing && a.expr(st.data.decl.value).kind == .fn_expr {
		return false
	}
	return true
}

// gen_program generates the program entry and returns its fn index.
fn (g &IRGen) gen_program() int {
	g.collect_foreign_vars()
	g.collect_globals()
	idx := g.fns.len
	g.fns << FnEntry{
		key: '__jit_entry'
	}
	g.fn_index['__jit_entry'] = idx
	g.begin_fn('__jit_entry')
	f := g.f
	if g.context_tid > 0 {
		size := g.size_of(g.context_tid)
		ctx := f.slot_addr(f.new_slot(size, g.align_of(g.context_tid)))
		f.memzero(ctx, size)
		f.store(f.slot_addr(g.ctx_slot), 0, ctx, 8)
	}
	main_ai := g.resolver.main_ai
	// Orders here are pretty close to the C backend
	g.resolver.set_ai(main_ai)
	for sid in g.resolver.all_asts[main_ai].body {
		st := g.resolver.all_asts[main_ai].stmt(sid)
		if is_global_decl(g.resolver.all_asts[main_ai], st) && st.data.decl.scope_id == w.c_global_ident {
			g.global_init(st)
		}
	}
	for pass in 0..2 {
		for ai, a in g.resolver.all_asts {
			if ai == main_ai {
				continue
			}
			g.resolver.set_ai(ai)
			for sid in a.body {
				st := a.stmt(sid)
				if is_global_decl(a, st) {
					is_simple := st.data.decl.value == ast.c_nothing || ast.is_simple_init_expr(a, st.data.decl.value)
					if (pass == 0) == is_simple {
						g.global_init(st)
					}
				} else if pass == 1 && st.kind != .decl && ast.is_module_init_stmt(a, sid) {
					g.resolver.local_types.clear()
					g.resolver.ref_params.clear()
					g.resolver.cur_scope = a.scope_id
					g.stmt(sid)
				}
			}
		}
	}
	g.resolver.set_ai(main_ai)
	a := g.resolver.all_asts[main_ai]
	for sid in a.body {
		st := a.stmt(sid)
		match st.kind {
			.struct_decl, .enum_decl, .alias_decl, .mark, .semicolon {}
			.decl {
				if is_global_decl(a, st) && st.data.decl.scope_id != w.c_global_ident {
					g.global_init(st)
				}
			}
			else {
				g.resolver.cur_scope = a.scope_id
				if g.is_comptime && sid == a.body[a.body.len - 1] && st.kind == .return_stmt {
					g.comptime_result(st)
				} else {
					g.stmt(sid)
				}
			}
		}
	}
	if !f.is_terminated() {
		f.emit(Inst{
			op: .ret
		})
	}
	// entry creates the `context` it modifies
	g.owns_ctx = false
	f.is_c_entry = true
	g.fns[idx].func = f
	return idx
}

// comptime_result stores the value of the `return` statement `st` of a compile time program as its result.
fn (g &IRGen) comptime_result(st ast.Stmt) {
	if st.data.es.expr == ast.c_nothing {
		return
	}
	v := g.expr_as(st.data.es.expr, g.comptime_tid)
	addr := g.f.new_reg(.gp)
	g.f.emit(Inst{
		op:  .global_addr
		dst: addr
		imm: g.comptime_off
	})
	g.store_val(addr, 0, v, g.comptime_tid)
}

// lower_program generates the IR of the program entry and of all fns it uses.
// lower_program returns the fn index of the lowered program entry.
pub fn (g &IRGen) lower_program() !int {
	entry := g.gen_program()
	for g.worklist.len > 0 {
		idx := g.worklist.pop()
		if g.fns[idx].func == nil {
			g.gen_fn(idx)
		}
	}
	if g.errors.len > 0 {
		return error(g.errors.join('\n', g.al))
	}
	return entry
}
