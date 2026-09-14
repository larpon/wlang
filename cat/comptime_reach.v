// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.types

struct ReachRefs {
mut:
	idents  map[string]bool
	methods map[string]bool
	locals  map[string]bool
}

struct ReachIndex {
mut:
	decls   map[string]ast.StmtId
	types   map[string]ast.StmtId
	methods map[string][]ast.StmtId
	by_name map[string][]ast.StmtId
	roots   []ast.StmtId
}

struct ReachQueue {
mut:
	queue          []ast.StmtId
	queued_idents  map[string]bool
	queued_methods map[string]bool
	visited_poly   map[string]bool // template fqi -> template `src` has been visited already
}

fn (mut c Cat) comptime_reachable_body(code_ast &ast.AST, run_call_expr_id ast.ExprId, fn_ident string, const_ident string) ![]ast.StmtId {
	$if trace_comptime ? {
		c.trace('>', @FN)
		defer(fn) { c.trace('<', @FN) }
	}
	mut index := comptime_reach_index_body(code_ast)

	mut kept := map[u32]bool{}
	mut rq := ReachQueue{}

	mut seed := ReachRefs{}
	comptime_reach_expr(code_ast, run_call_expr_id, mut seed)
	for sid in index.roots {
		kept[u32(sid)] = true
		comptime_reach_stmt(code_ast, sid, mut seed)
	}
	c.comptime_reach_enqueue(index, seed, mut rq)

	for rq.queue.len > 0 {
		sid := rq.queue.pop()
		if u32(sid) in kept {
			continue
		}
		kept[u32(sid)] = true
		mut refs := ReachRefs{}
		comptime_reach_stmt(code_ast, sid, mut refs)
		c.comptime_reach_enqueue(index, refs, mut rq)
		stmt := code_ast.stmt(sid)
		if stmt is ast.UnionOrStructDeclStmt {
			rq.queue << index.methods[stmt.ident]
		} else if stmt is ast.EnumDeclStmt {
			rq.queue << index.methods[stmt.ident]
		} else if stmt is ast.AliasDeclStmt {
			rq.queue << index.methods[stmt.ident]
		}
	}

	{
		// TODO: this should be fixed at some point
		// `comptime_bake_poly` bakes pending poly instances *into* the throwaway AST.
		// The baked/produced decls are needed even when nothing use them.
		// Without this baked `Mapped_Opts` gets a `w_Opts` field that C cgen never declare (`tests/vm/comptime_modify_baked_poly_type_arg.w`).

		mut inst_refs := ReachRefs{}
		for _, inst in c.poly_instances {
			for arg in inst.args {
				comptime_reach_type(code_ast, arg, mut inst_refs)
			}
		}
		mut type_queue := inst_refs.idents.keys()
		mut types_seen := map[string]bool{}
		for type_queue.len > 0 {
			ident := type_queue.pop()
			if ident in types_seen {
				continue
			}
			types_seen[ident] = true
			sid := index.types[ident] or { continue }
			if u32(sid) in kept {
				continue
			}
			kept[u32(sid)] = true
			mut trefs := ReachRefs{}
			comptime_reach_stmt(code_ast, sid, mut trefs)
			type_queue << trefs.idents.keys()
		}
	}

	if const_ident != '' && const_ident in rq.queued_idents {
		return error('compile time `\$run` function "${fn_ident}" depend on constant "${const_ident}" it produces')
	}

	mut out := []ast.StmtId{cap: kept.len}
	for sid in code_ast.body {
		if u32(sid) in kept {
			out << sid
		}
	}
	return out
}

fn (c &Cat) comptime_reach_enqueue(index ReachIndex, refs ReachRefs, mut rq ReachQueue) {
	for ident, _ in refs.idents {
		if ident in rq.queued_idents {
			continue
		}
		rq.queued_idents[ident] = true
		if sid := index.decls[ident] {
			rq.queue << sid
		}
		if sid := index.types[ident] {
			rq.queue << sid
		}
		c.comptime_reach_poly(index, ident, mut rq)
	}
	for name, _ in refs.methods {
		if name in rq.queued_methods {
			continue
		}
		rq.queued_methods[name] = true
		rq.queue << index.by_name[name]
		c.comptime_reach_poly(index, name, mut rq)
	}
}

// comptime_reach_poly walks `ident` of every polymorphic template, to figure out what should actually be baked for a specific `$run`.
fn (c &Cat) comptime_reach_poly(index ReachIndex, ident string, mut rq ReachQueue) {
	if ident in c.poly_template_idents {
		for fqi, tmpl in c.poly_templates {
			if tmpl.ident != ident || fqi in rq.visited_poly {
				continue
			}
			rq.visited_poly[fqi] = true
			mut refs := ReachRefs{}
			comptime_reach_stmt(tmpl.src, tmpl.decl_id, mut refs)
			c.comptime_reach_enqueue(index, refs, mut rq)
		}
	}
	for fqi, pt in c.poly_types {
		if pt.ident != ident || fqi in rq.visited_poly {
			continue
		}
		rq.visited_poly[fqi] = true
		mut refs := ReachRefs{}
		comptime_reach_stmt(pt.src, pt.decl_id, mut refs)
		c.comptime_reach_enqueue(index, refs, mut rq)
	}
}

fn comptime_reach_index_body(code_ast &ast.AST) ReachIndex {
	mut index := ReachIndex{}
	for sid in code_ast.body {
		if is_runtime_only_stmt(code_ast, sid) {
			continue
		}
		stmt := code_ast.stmt(sid)
		match stmt {
			ast.DeclStmt {
				if stmt.ident == w.c_main_fn_ident {
					continue
				}
				value := code_ast.expr(stmt.value)
				if value is ast.FnExpr && value.is_method {
					if receiver := value.receiver() {
						index.methods[receiver.type.method_receiver_ident()] << sid
					}
					index.by_name[value.ident] << sid
					continue
				}
				if stmt.ident !in index.decls {
					index.decls[stmt.ident] = sid
				}
			}
			ast.UnionOrStructDeclStmt {
				if stmt.ident !in index.types {
					index.types[stmt.ident] = sid
				}
			}
			ast.EnumDeclStmt {
				if stmt.ident !in index.types {
					index.types[stmt.ident] = sid
				}
			}
			ast.AliasDeclStmt {
				if stmt.ident !in index.types {
					index.types[stmt.ident] = sid
				}
			}
			else {
				index.roots << sid
			}
		}
	}
	return index
}

fn comptime_reach_stmt(code_ast &ast.AST, sid ast.StmtId, mut refs ReachRefs) {
	if sid == ast.c_nothing {
		return
	}
	stmt := code_ast.stmt(sid)
	match stmt {
		ast.ErrorStmt, ast.BreakStmt, ast.ContinueStmt, ast.SemicolonStmt, ast.CBlockStmt,
		ast.ImportStmt, ast.MarkStmt {}
		ast.AssertStmt {
			comptime_reach_expr(code_ast, stmt.expr, mut refs)
			comptime_reach_expr(code_ast, stmt.message, mut refs)
		}
		ast.PrintStmt {
			comptime_reach_expr(code_ast, stmt.expr, mut refs)
		}
		ast.BlockStmt {
			for s in stmt.body {
				comptime_reach_stmt(code_ast, s, mut refs)
			}
		}
		ast.ExprStmt {
			comptime_reach_expr(code_ast, stmt.expr, mut refs)
		}
		ast.DeclStmt {
			comptime_reach_type(code_ast, stmt.type_hint, mut refs)
			if foreign := stmt.foreign {
				refs.idents[foreign.lib] = true
			}
			comptime_reach_expr(code_ast, stmt.value, mut refs)
			refs.locals[stmt.ident] = true
		}
		ast.ForStmt {
			comptime_reach_stmt(code_ast, stmt.init, mut refs)
			for s in stmt.prelude {
				comptime_reach_stmt(code_ast, s, mut refs)
			}
			if stmt.ident != '' {
				refs.locals[stmt.ident] = true
			}
			if stmt.key_ident != '' {
				refs.locals[stmt.key_ident] = true
			}
			comptime_reach_expr(code_ast, stmt.cond, mut refs)
			comptime_reach_expr(code_ast, stmt.incr, mut refs)
			comptime_reach_stmt(code_ast, stmt.body, mut refs)
		}
		ast.ReturnStmt {
			comptime_reach_expr(code_ast, stmt.expr, mut refs)
		}
		ast.UnionOrStructDeclStmt {
			for field in stmt.fields {
				comptime_reach_type(code_ast, field.type, mut refs)
				comptime_reach_expr(code_ast, field.default, mut refs)
			}
		}
		ast.EnumDeclStmt {
			for field in stmt.fields {
				comptime_reach_expr(code_ast, field.value, mut refs)
			}
		}
		ast.AliasDeclStmt {
			comptime_reach_type(code_ast, stmt.target_type, mut refs)
		}
		ast.CompTimeStmt {
			comptime_reach_stmt(code_ast, stmt.stmt, mut refs)
		}
		ast.ContextPushStmt {
			comptime_reach_stmt(code_ast, stmt.body, mut refs)
		}
		ast.DeferStmt {
			comptime_reach_stmt(code_ast, stmt.body, mut refs)
		}
	}
}

fn comptime_reach_expr(code_ast &ast.AST, eid ast.ExprId, mut refs ReachRefs) {
	if eid == ast.c_nothing {
		return
	}
	expr := code_ast.expr(eid)
	match expr {
		ast.ErrorExpr, ast.NilExpr, ast.BasicLitExpr, ast.ContextExpr, ast.EnumValueExpr,
		ast.CompTimeConstExpr, ast.MarkExpr {}
		ast.StringInterLitExpr {
			for id in expr.expr_ids {
				comptime_reach_expr(code_ast, id, mut refs)
			}
			comptime_reach_expr(code_ast, expr.at_expr, mut refs)
		}
		ast.UnionOrStructInitExpr {
			refs.idents[expr.type_ident] = true
			for arg in expr.poly_args {
				comptime_reach_type(code_ast, arg, mut refs)
			}
			for kv in expr.fields {
				comptime_reach_expr(code_ast, kv.value, mut refs)
			}
		}
		ast.ArrayInitExpr {
			comptime_reach_type(code_ast, expr.type, mut refs)
			for id in expr.exprs {
				comptime_reach_expr(code_ast, id, mut refs)
			}
			comptime_reach_expr(code_ast, expr.init, mut refs)
			comptime_reach_expr(code_ast, expr.cap, mut refs)
			comptime_reach_expr(code_ast, expr.len, mut refs)
			comptime_reach_expr(code_ast, expr.allocator, mut refs)
		}
		ast.MapInitExpr {
			comptime_reach_type(code_ast, expr.key_type, mut refs)
			comptime_reach_type(code_ast, expr.value_type, mut refs)
			for kv in expr.kv_exprs {
				comptime_reach_expr(code_ast, kv.key, mut refs)
				comptime_reach_expr(code_ast, kv.value, mut refs)
			}
			comptime_reach_expr(code_ast, expr.allocator, mut refs)
		}
		ast.IdentExpr {
			if expr.value !in refs.locals {
				refs.idents[expr.value] = true
			}
		}
		ast.InfixExpr {
			comptime_reach_expr(code_ast, expr.left, mut refs)
			comptime_reach_expr(code_ast, expr.right, mut refs)
		}
		ast.PrefixExpr {
			comptime_reach_expr(code_ast, expr.right, mut refs)
		}
		ast.AssignExpr {
			comptime_reach_expr(code_ast, expr.left, mut refs)
			comptime_reach_expr(code_ast, expr.right, mut refs)
		}
		ast.CallExpr {
			comptime_reach_expr(code_ast, expr.callee, mut refs)
			for arg in expr.args {
				comptime_reach_expr(code_ast, arg, mut refs)
			}
			comptime_reach_stmt(code_ast, expr.or_block, mut refs)
			for arg in expr.poly_args {
				comptime_reach_type(code_ast, arg, mut refs)
			}
			if tt := expr.thread_type {
				comptime_reach_type(code_ast, tt, mut refs)
			}
		}
		ast.IndexExpr {
			comptime_reach_expr(code_ast, expr.left, mut refs)
			comptime_reach_expr(code_ast, expr.index, mut refs)
			comptime_reach_stmt(code_ast, expr.or_block, mut refs)
		}
		ast.MemberExpr {
			refs.methods[expr.ident] = true
			comptime_reach_expr(code_ast, expr.left, mut refs)
			comptime_reach_expr(code_ast, expr.dyn_ident, mut refs)
		}
		ast.GroupExpr {
			comptime_reach_expr(code_ast, expr.expr, mut refs)
		}
		ast.FnExpr {
			for param in expr.params {
				refs.locals[param.ident] = true
				comptime_reach_type(code_ast, param.type, mut refs)
			}
			if rt := expr.return_type {
				comptime_reach_type(code_ast, rt, mut refs)
			}
			if foreign := expr.foreign {
				refs.idents[foreign.lib] = true
			}
			comptime_reach_stmt(code_ast, expr.modify_body, mut refs)
			comptime_reach_stmt(code_ast, expr.body, mut refs)
		}
		ast.CompTimeExpr {
			comptime_reach_expr(code_ast, expr.expr, mut refs)
			for arg in expr.poly_args {
				comptime_reach_type(code_ast, arg, mut refs)
			}
		}
		ast.CastExpr {
			comptime_reach_type(code_ast, expr.type, mut refs)
			comptime_reach_expr(code_ast, expr.expr, mut refs)
		}
		ast.IfExpr {
			if expr.is_match() {
				comptime_reach_expr(code_ast, expr.match_expr, mut refs)
			}
			if expr.unwrap_ident != '' {
				refs.locals[expr.unwrap_ident] = true
			}
			comptime_reach_expr(code_ast, expr.cond, mut refs)
			comptime_reach_stmt(code_ast, expr.body, mut refs)
			for ei in expr.elseif {
				for s in ei.prelude {
					comptime_reach_stmt(code_ast, s, mut refs)
				}
				comptime_reach_expr(code_ast, ei.cond, mut refs)
				comptime_reach_stmt(code_ast, ei.body, mut refs)
			}
			comptime_reach_stmt(code_ast, expr.else, mut refs)
		}
	}
}

fn comptime_reach_type(code_ast &ast.AST, t types.Type, mut refs ReachRefs) {
	match t {
		types.Err, types.Nil, types.Void, types.Primitive, types.String, types.Rune, types.FFILib,
		types.PolyParam {}
		types.TRef {
			refs.idents[t.ident] = true
		}
		types.Deferred {
			refs.idents[t.ident] = true
			for arg in t.poly_args {
				comptime_reach_type(code_ast, arg, mut refs)
			}
		}
		types.Array {
			comptime_reach_type(code_ast, t.value_type, mut refs)
		}
		types.FixedArray {
			comptime_reach_type(code_ast, t.value_type, mut refs)
			if t.len_expr != 0 {
				comptime_reach_expr(code_ast, ast.ExprId(t.len_expr), mut refs)
			}
		}
		types.FnType {
			for param in t.params {
				comptime_reach_type(code_ast, param.type, mut refs)
			}
			if rt := t.return_type {
				comptime_reach_type(code_ast, rt, mut refs)
			}
		}
		types.Map {
			comptime_reach_type(code_ast, t.key_type, mut refs)
			comptime_reach_type(code_ast, t.value_type, mut refs)
		}
		types.Struct {
			refs.idents[t.ident] = true
			for field in t.fields {
				comptime_reach_type(code_ast, field.type, mut refs)
			}
		}
		types.Union {
			refs.idents[t.ident] = true
			for field in t.fields {
				comptime_reach_type(code_ast, field.type, mut refs)
			}
		}
		types.Enum {
			refs.idents[t.ident] = true
		}
		types.Alias {
			refs.idents[t.ident] = true
			comptime_reach_type(code_ast, t.target_type, mut refs)
		}
		types.OptionType {
			comptime_reach_type(code_ast, t.value_type, mut refs)
		}
		types.ResultType {
			comptime_reach_type(code_ast, t.value_type, mut refs)
		}
		types.PolyValue {
			if t.expr != 0 {
				comptime_reach_expr(code_ast, ast.ExprId(t.expr), mut refs)
			}
		}
	}
}
