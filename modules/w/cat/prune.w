// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast

$if @d.time_cat || @d.time_all {
	$import time
}

// reachable_decl_keys returns keys of all declarations reachable from the program.
fn (c &Cat) reachable_decl_keys() #[string]bool {
	seen := #[string]bool{@allocator: c.allocator}
	todo := []string{cap: 64, @allocator: c.allocator}
	todo << c.program_key
	for _, sym in c.program.syms {
		if sym.kind == .variable || (sym.kind == .function && sym.key == w.c_main_fn_scope_id) {
			todo << sym.key
		}
	}
	for todo.len > 0 {
		key := todo.pop()
		if key in seen {
			continue
		}
		seen[key] = true
		if key in c.use_edges {
			for used_key in c.use_edges[key] {
				if used_key !in seen {
					todo << used_key
				}
			}
		}
	}
	todo.free()
	return seen
}

// prune_unused_decls drops all fns, methods and globals not used by reachable code.
fn (c &Cat) prune_unused_decls() {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			c.trace_time('prune', sw.elapsed().nanoseconds())
		}
	}
	live := c.reachable_decl_keys()
	c.check_foreign_flags(live)
	if c.has_errors {
		return
	}
	for unit in c.units {
		c.prune_unit(unit, live)
	}
	live.free()
}

// decl_key returns key of top level declaration `sid`, or `''` if it is not a fn or a global.
fn (c &Cat) decl_key(a &ast.Ast, sid ast.StmtId) string {
	st :: a.stmt(sid)
	if st.kind != .decl {
		return ''
	}
	decl :: st.data.decl
	if decl.value != ast.c_nothing && a.expr_kind(decl.value) == .fn_expr {
		return ast.fn_scope_id(c.ts, a.fn_data(a.expr(decl.value)))
	}
	return c.facts.intern('${decl.scope_id}.${decl.ident}'@(c.facts.allocator))
}

fn (c &Cat) prune_unit(unit &Unit, live #[string]bool) {
	a := unit.code_ast
	out := []ast.StmtId{cap: int(a.body.len), @allocator: a.allocator}
	builtin_end := 0
	for i, sid in a.body {
		if unit.is_program && i == c.builtin_stmt_count {
			builtin_end = int(out.len)
		}
		st := a.stmt(sid)
		if st.kind == .struct_decl && a.struct_decl_data(st).poly_params.len > 0 {
			// poly struct templates are baked into instances
			continue
		}
		if st.kind == .decl && st.data.decl.value != ast.c_nothing && a.expr_kind(st.data.decl.value) == .comptime_expr {
			comptime_ident :: a.expr(st.data.decl.value).data.ct.ct_ident
			if comptime_ident == .system_library || comptime_ident == .library {
				a.delete_stmt(sid)
				continue
			}
		}
		key := c.decl_key(a, sid)
		if key == '' || key in live {
			out << sid
			continue
		}
		if unit.is_program && i >= c.builtin_stmt_count && !c.is_fn_decl(a, sid) {
			// script globals are kept, their initializers run
			out << sid
			continue
		}
		decl :: a.stmt(sid).data.decl
		if decl.value != ast.c_nothing && a.expr_kind(decl.value) == .fn_expr {
			decl_fn :: a.fn_data(a.expr(decl.value))
			if decl_fn.is_method {
				// method lookups must not find it either
				c.facts.remove_unused_method(key, decl_fn.value)
			}
		}
		if a.stmt_kind(sid) == .decl {
			// NOTE: all fn nodes in the tree are emitted
			a.delete_expr(decl.value)
		}
	}
	if unit.is_program {
		if c.builtin_stmt_count >= int(a.body.len) {
			builtin_end = int(out.len)
		}
		c.builtin_stmt_count = builtin_end
	}
	a.body = out

	for i := 1; i < int(a.exprs.len); i++ {
		if a.expr_kind(ast.ExprId(i)) == .fn_expr && !unit.rewritten_exprs.get(ast.ExprId(i)) {
			// NOTE: only the fn node, a fn in a field default is a template
			a.set_expr(ast.ExprId(i), ast.Expr{
				kind: .mark
				data: ast.ExprData{mark: ast.MarkData{mark_kind: .deleted}}
			})
		}
	}
}

@[inline]
fn (c &Cat) is_fn_decl(a &ast.Ast, sid ast.StmtId) bool {
	decl :: a.stmt(sid).data.decl
	return decl.value != ast.c_nothing && a.expr_kind(decl.value) == .fn_expr
}

// TODO: needs a better name
fn (c &Cat) prepare_entry() {
	unit := c.program
	a := unit.code_ast
	c.fn_ctx = c.make_fn_ctx(unit, w.c_main_fn_ident, c.program_key, 0)
	c.add_use_edge(c.entry_key)
	c.fn_ctx.key = c.entry_key
	c.fn_ctx.scope_id = unit.scope_id
	c.fn_ctx.pre_stmts = []ast.StmtId{@allocator: c.fn_ctx.unit.code_ast.allocator}
	pos := if a.body.len > 0 { a.stmt(a.body[int(a.body.len) - 1]).pos } else { w.Pos{} }
	c.entry_pre = []ast.StmtId{@allocator: a.allocator}
	c.entry_post = []ast.StmtId{@allocator: a.allocator}
	has_main :: w.c_main_fn_ident in unit.syms && unit.syms[w.c_main_fn_ident].kind == .function
	c.facts.code.has_fn_main = has_main
	if c.type_of_builtin(w.c_builtin_context_ident) > 0 {
		c.mark_context_used()
		ctx_type := c.type_of_builtin(w.c_builtin_context_ident)
		init := c.type_zero_value(ctx_type, pos)
		for pre_sid in c.fn_ctx.pre_stmts {
			c.entry_pre << pre_sid
		}
		c.fn_ctx.pre_stmts.clear()
		ctx := c.make_expr(ast.Expr{kind: .context_expr, pos: pos}, ctx_type)
		c.entry_pre << c.make_assign_stmt(ctx, init, pos)
		c.entry_pre << c.make_mark_stmt(.context_init_end, pos)
	}
	if has_main {
		sym := unit.syms[w.c_main_fn_ident]
		call_pos := w.Pos{}
		call := c.make_call(c.make_ident(w.c_main_fn_ident, unit.scope_id, sym.tid, call_pos), []ast.ExprId{@allocator: a.allocator}, 0, call_pos)
		c.entry_post << c.make_expr_stmt(call, call_pos)
	}
	has_exports :: c.use_exported_fns()
	if c.keep_pub_fns {
		for _, sym in unit.syms {
			if sym.kind == .function && sym.is_pub && !sym.is_poly {
				c.use_decl(sym)
			}
		}
	}
	if has_exports && w.c_mem_module in c.unit_index_by_key {
		mem_unit :: c.units[c.unit_index_by_key[w.c_mem_module]]
		if w.c_mem_free_lazy_arena_fn in mem_unit.syms {
			c.use_decl(mem_unit.syms[w.c_mem_free_lazy_arena_fn])
		}
	}
	if has_main && w.c_mem_module in c.unit_index_by_key {
		mem_unit :: c.units[c.unit_index_by_key[w.c_mem_module]]
		if w.c_mem_free_lazy_arena_fn in mem_unit.syms {
			sym := mem_unit.syms[w.c_mem_free_lazy_arena_fn]
			c.use_decl(sym)
			for field in [2]string{w.c_temp_allocator_field, w.c_error_allocator_field} {
				ctx_type := c.type_of_builtin(w.c_builtin_context_ident)
				ctx := c.make_expr(ast.Expr{kind: .context_expr, pos: pos}, ctx_type)
				arg := c.make_member(ctx, field, unit.scope_id, c.allocator_type(), pos)
				callee := c.make_member(c.make_ident(w.c_mem_module, unit.scope_id, 0, pos), w.c_mem_free_lazy_arena_fn, unit.scope_id, sym.tid, pos)
				c.entry_post << c.make_expr_stmt(c.make_call(callee, c.make_args(arg), 0, pos), pos)
			}
		}
	}
}

// use_exported_fns queues all `@[export]` functions and methods of *all* units and the builtin prelude for checking.
// use_exported_fns returns `true` if more than zero exported functions was checked.
fn (c &Cat) use_exported_fns() bool {
	has_exports := false
	for k in 0..c.units.len + 1 {
		unit := if k < c.units.len { c.units[k] } else { c.builtin }
		for _, sym in unit.syms {
			if sym.kind == .function && c.is_exported(sym) {
				c.use_decl(sym)
				has_exports = true
			}
		}
	}
	for _, sym in c.methods {
		if c.is_exported(sym) {
			c.use_decl(sym)
			has_exports = true
		}
	}
	return has_exports
}

fn (c &Cat) is_exported(sym Sym) bool {
	a := sym.unit.code_ast
	attrs :: a.fn_data(a.expr(sym.expr)).attributes
	return !sym.is_poly && (attrs.has(w.c_attr_export) || attrs.has(w.c_attr_jni_export))
}

fn (c &Cat) finish_program() {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			c.trace_time('finish_program', sw.elapsed().nanoseconds())
		}
	}
	for unit in c.units {
		if !unit.is_program {
			c.add_global_inits(unit)
		}
	}
	// NOTE: mutually recursive module fns get a global slot in the VM backend, see `solver.in_cycle`
	if c.build_env.backend == .vm {
		for from, used_keys in c.use_edges {
			c.facts.solver.add_once(from, used_keys)
		}
	}
	unit := c.program
	a := unit.code_ast
	pos := if a.body.len > 0 { a.stmt(a.body[int(a.body.len) - 1]).pos } else { w.Pos{} }
	c.fn_ctx = c.make_fn_ctx(unit, w.c_main_fn_ident, c.program_key, 0)
	out := []ast.StmtId{cap: int(a.body.len + c.entry_pre.len + c.entry_post.len) + 2, @allocator: a.allocator}
	for i := 0; i < c.builtin_stmt_count && i < int(a.body.len); i++ {
		sid := a.body[i]
		kind :: a.stmt_kind(sid)
		if c.builtin_types != nil && (kind == .struct_decl || kind == .enum_decl || kind == .alias_decl) {
			c.builtin_types.body << c.builtin_types.copy_stmt_from(a, sid)
			continue
		}
		c.emit_with_inits(unit, sid, &out)
	}
	out << c.make_mark_stmt(.builtin_end, pos)
	for pre_sid in c.entry_pre {
		out << pre_sid
	}
	// fns added by the CAT, like generated methods and instances, come first
	for i := c.builtin_stmt_count; i < int(a.body.len); i++ {
		if int(a.body[i]) in c.added_fns {
			out << a.body[i]
		}
	}
	if c.facts.code.has_fn_main {
		// globals of a program with `main` can be declared in any order and are initialized before anything runs
		c.ordered_globals(a, &out)
		for i := c.builtin_stmt_count; i < int(a.body.len); i++ {
			if a.stmt_kind(a.body[i]) != .decl && int(a.body[i]) !in c.added_fns {
				out << a.body[i]
			}
		}
	} else {
		for i := c.builtin_stmt_count; i < int(a.body.len); i++ {
			if int(a.body[i]) !in c.added_fns {
				c.emit_with_inits(unit, a.body[i], &out)
			}
		}
	}
	if c.entry_post.len > 0 {
		out << c.make_mark_stmt(.main_start, pos)
	}
	for post_sid in c.entry_post {
		out << post_sid
	}
	a.body = out
}

// rewrite_decl_once rewrites `sym` if it is not rewritten yet.
fn (c &Cat) rewrite_decl_once(sym Sym) {
	if sym.key in c.rewritten_keys {
		return
	}
	c.rewritten_keys[sym.key] = true
	c.rewrite_decl(sym)
}

// make_mark_stmt returns a new mark statement of `kind`.
fn (c &Cat) make_mark_stmt(kind ast.MarkKind, pos w.Pos) ast.StmtId {
	return c.make_stmt(ast.Stmt{
		kind: .mark
		pos:  pos
		data: ast.StmtData{mark: ast.StmtMarkData{mark_kind: kind}}
	})
}

// add_global_inits inserts statements initializing globals of `unit` before and after their declarations.
fn (c &Cat) add_global_inits(unit &Unit) {
	if unit.global_init_stmts.len == 0 && unit.global_init_temps.len == 0 {
		return
	}
	a := unit.code_ast
	out := []ast.StmtId{cap: int(a.body.len) + 8, @allocator: a.allocator}
	builtin_end := c.builtin_stmt_count
	for i, sid in a.body {
		if int(sid) in unit.global_init_temps && a.stmt_kind(sid) == .decl {
			for init_sid in unit.global_init_temps[int(sid)] {
				out << init_sid
				if unit.is_program && i < c.builtin_stmt_count {
					builtin_end++
				}
			}
		}
		out << sid
		if int(sid) in unit.global_init_stmts && a.stmt_kind(sid) == .decl {
			for init_sid in unit.global_init_stmts[int(sid)] {
				out << init_sid
				if unit.is_program && i < c.builtin_stmt_count {
					builtin_end++
				}
			}
		}
	}
	if unit.is_program {
		c.builtin_stmt_count = builtin_end
	}
	a.body = out
}

// ordered_globals appends program declarations from `builtin_stmt_count` to `out`, all globals after the
// declarations their initializers use.
fn (c &Cat) ordered_globals(a &ast.Ast, out &[]ast.StmtId) {
	keys := #[string]int{@allocator: c.allocator}
	done := #[int]bool{@allocator: c.allocator}
	for i := c.builtin_stmt_count; i < int(a.body.len); i++ {
		sid := a.body[i]
		if int(sid) in c.added_fns {
			done[i] = true
		} else if a.stmt_kind(sid) == .decl {
			keys[c.decl_key(a, sid)] = i
		}
	}
	for i := c.builtin_stmt_count; i < int(a.body.len); i++ {
		c.emit_global(a, i, keys, &done, out)
	}
	keys.free()
	done.free()
}

// emit_global appends declaration at body index `i` to `out`, after globals and fns its initializer uses.
// NOTE: the VM runs a fn declaration before the fn can be called.
fn (c &Cat) emit_global(a &ast.Ast, i int, keys #[string]int, done &#[int]bool, out &[]ast.StmtId) {
	sid := a.body[i]
	if i in done || a.stmt_kind(sid) != .decl {
		return
	}
	done[i] = true
	key := c.decl_key(a, sid)
	if key in c.use_edges {
		for used_key in c.use_edges[key] {
			if used_key in keys {
				c.emit_global(a, keys[used_key], keys, done, out)
			}
		}
	}
	c.emit_with_inits(c.program, sid, out)
}

// order_by_deps returns `stmts` with all declarations from index `start` after the declarations they use,
// unless they use each other.
fn (c &Cat) order_by_deps(a &ast.Ast, stmts []ast.StmtId, start int) []ast.StmtId {
	out := []ast.StmtId{cap: stmts.len, @allocator: c.allocator}
	keys := #[string]int{@allocator: c.allocator}
	for i, sid in stmts {
		if i < start {
			out << sid
		} else if a.stmt_kind(sid) == .decl {
			keys[c.decl_key(a, sid)] = i
		}
	}
	done := #[int]bool{@allocator: c.allocator}
	for i := start; i < stmts.len; i++ {
		c.emit_dep_first(a, stmts, i, keys, &done, &out)
	}
	return out
}

// emit_dep_first appends `stmts[i]` to `out`, after the declarations of `stmts` it uses.
fn (c &Cat) emit_dep_first(a &ast.Ast, stmts []ast.StmtId, i int, keys #[string]int, done &#[int]bool, out &[]ast.StmtId) {
	if i in done {
		return
	}
	done[i] = true
	sid := stmts[i]
	if a.stmt_kind(sid) == .decl {
		key := c.decl_key(a, sid)
		if key in c.use_edges {
			for used_key in c.use_edges[key] {
				if used_key in keys {
					c.emit_dep_first(a, stmts, keys[used_key], keys, done, out)
				}
			}
		}
	}
	out << sid
}

// emit_with_inits appends program statement `sid` to `out`, with initializer statements of a global before
// and after it. Globals of an unscoped block, like statements after a top level `defer`, get them inside the block.
fn (c &Cat) emit_with_inits(unit &Unit, sid ast.StmtId, out &[]ast.StmtId) {
	a := unit.code_ast
	st :: a.stmt(sid)
	if st.kind == .block && !st.data.block.is_scoped {
		body := []ast.StmtId{cap: int(st.data.block.body.len), @allocator: a.allocator}
		for child_sid in st.data.block.body {
			c.emit_with_inits(unit, child_sid, &body)
		}
		a.stmt_ref(sid).data.block.body = body
		out << sid
		return
	}
	if int(sid) in unit.global_init_temps {
		for init_sid in unit.global_init_temps[int(sid)] {
			out << init_sid
		}
	}
	out << sid
	if int(sid) in unit.global_init_stmts {
		for init_sid in unit.global_init_stmts[int(sid)] {
			out << init_sid
		}
	}
}
