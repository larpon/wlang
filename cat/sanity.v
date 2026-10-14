// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast

$if time_cat ? || time_all ? {
	import time
}

fn (mut c Cat) sanity_check_c_ffi_flags(mut code_ast ast.AST) {
	if c.env.backend != .c {
		return
	}
	mut flagged := map[string]bool{}
	for f in c.facts.c_flags {
		flagged[f.lib] = true
	}
	mut used := map[string]w.Pos{}
	collect_foreign_libs(code_ast, mut used)
	for _, mod in c.facts.modules {
		collect_foreign_libs(mod, mut used)
	}
	mut libs := used.keys()
	libs.sort()
	for lib in libs {
		if lib in flagged {
			continue
		}
		c.error_type(mut code_ast, 'C target: `\$foreign` library `${lib}` is used but no C `\$flag` is set for it',
			pos:     used[lib]
			details: w.Details{
				text: 'add a `\$c ${lib} { ... }` block, e.g. `\$c ${lib} { \$flag .ld -l<name> }` (link) or `\$c ${lib} { #include <...> }`'
			}
		)
	}
}

fn collect_foreign_libs(code_ast &ast.AST, mut used map[string]w.Pos) {
	for sid in code_ast.body {
		stmt := code_ast.stmt(sid)
		if stmt is ast.DeclStmt {
			if foreign := stmt.foreign.get() {
				if foreign.lib !in used {
					used[foreign.lib] = stmt.pos
				}
				continue
			}
			value := code_ast.expr(stmt.value)
			if value is ast.FnExpr {
				if foreign := value.foreign.get() {
					if foreign.lib !in used {
						used[foreign.lib] = stmt.pos
					}
				}
			}
		}
	}
}

fn (mut c Cat) sanity_checks(code_ast ast.AST) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.type} "${code_ast.scope_id}")') }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}

	// At this point all comptime_stmt/comptime_expr should have been resolved
	assert c.facts.stats.comptime.exprs() == 0
	assert c.facts.stats.comptime.stmts() == 0
	assert c.facts.stats.comptime.const_expr == 0
	assert c.facts.stats.comptime.dyn_member_expr == 0
	assert c.facts.stats.comptime.pending() == 0

	// All defer stmts should have been rewritten by now
	assert c.facts.stats.defer.stmts() == 0

	// ... and all desugaring nodes should have been rewritten/eaten by rewrite stages
	assert c.facts.stats.desugar.total() == 0, 'program AST has unconsumed desugar nodes: ${c.facts.stats.desugar}'

	// Check balances for every AST / module also
	for alias, ast_stats in c.facts.ast_stats {
		assert ast_stats.comptime.pending() == 0, 'module "${alias}" has unresolved comptime nodes: ${ast_stats.comptime}'
		assert ast_stats.defer.stmts() == 0, 'module "${alias}" has unrewritten defer stmts'
		assert ast_stats.desugar.total() == 0, 'module "${alias}" has unbalanced desugar nodes: ${ast_stats.desugar}'
	}

	for k, v in c.facts.scopes {
		assert !k.contains(w.c_unused_scope_id)
		assert !k.split('.').contains(w.c_builtin_ident), 'facts.scopes should not contain any trace of "builtin" (key: ${k})'
		for ident, object in v.objects {
			// Assert no Deferred types left in the type system.
			assert !object.type().has_deferred(), 'scope "${k}" object "${ident}" (${object.type_name()}) has unresolved Deferred type: ${object.type().debug()}'
		}
	}

	for i in 1 .. code_ast.exprs.len {
		expr := code_ast.exprs[i]
		if expr is ast.UnionOrStructInitExpr {
			// Check that all trailing struct `<deferred>` markers have been resolved
			assert expr.type_ident != w.c_deferred_struct_type_ident, 'unresolved `${w.c_deferred_struct_type_ident}` in struct init at expr[${i}]'
			// All `...<expr>` spreads should have been expanded
			assert expr.spread_field(code_ast) == none, 'left-over `${w.c_spread_init_key}` spread in `${expr.type_ident}{...}` init at expr[${i}]'
		}
		if expr is ast.CallExpr && expr.or_block != ast.c_nothing {
			block := code_ast.stmt(expr.or_block)
			if block is ast.BlockStmt {
				assert block.scope_id != '', 'expr[${i}] has empty scope_id. Did a rewrite pass mishandle something?'
			}
		}
		if expr is ast.EnumValueExpr {
			assert false, 'expr[${i}] is an EnumValueExpr, it should have been rewritten by now...'
		}
		if expr is ast.MemberExpr {
			assert expr.dyn_ident == ast.c_nothing, 'expr[${i}] is a dynamic member access `.\$(...)`, it should have been resolved by now...'
		}
		// TODO: for all node types that have `scope_id` both expr AND stmt, check that they contain no `w.c_unused_scope_id`...
	}

	assert code_ast.errors.len == 0

	c.sanity_check_orphaned_nodes(code_ast)
}

// sanity_check_orphaned_nodes reports nodes (`code_ast.exprs`/`code_ast.stmts`) that the checker walk never touches.
// Such nodes are typically produced when the CAT replaces a node via `set_expr`/`set_stmt`, or when modules are
// merged in but only a subset of decls makes it into `code_ast.body`.
// NOTE: Some `MarkStmt`/`MarkExpr` nodes (e.g. `.deleted`) can be intentionally skipped.
// TODO: This is a way to see/mark unused nodes???! Let's maybe use that over the clumsy usage_collect some day??!
fn (mut c Cat) sanity_check_orphaned_nodes(code_ast ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.type} "${code_ast.scope_id}")') }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	$if dump_orphaned ? {
		touched_exprs := c.checker.touched_exprs.sorted().map(u32(it))
		touched_stmts := c.checker.touched_stmts.sorted().map(u32(it))
		mut orphaned_expr_ids := []u32{}
		mut orphaned_stmt_ids := []u32{}
		for id in collect_orphaned(touched_exprs, u32(code_ast.exprs.len)) {
			if code_ast.exprs[id] is ast.MarkExpr {
				continue
			}
			orphaned_expr_ids << id
		}
		for id in collect_orphaned(touched_stmts, u32(code_ast.stmts.len)) {
			if code_ast.stmts[id] is ast.MarkStmt {
				continue
			}
			orphaned_stmt_ids << id
		}
		if orphaned_expr_ids.len > 0 || orphaned_stmt_ids.len > 0 {
			total_exprs := code_ast.exprs.len - 1
			total_stmts := code_ast.stmts.len - 1
			eprintln('${c.wtrace.indent('!')} cat ${@FN} orphaned nodes: ${orphaned_expr_ids.len}/${total_exprs} expr(s), ${orphaned_stmt_ids.len}/${total_stmts} stmt(s)')
			indent := c.wtrace.indent('!')
			for id in orphaned_stmt_ids {
				mut f := ast.Fmt{}
				src := f.walk(code_ast, ast.StmtId(id)).trim_right('\n')
				eprintln('${indent}   stmt[${id}] (${code_ast.stmts[id].type_name().all_after_last('.')}): ${src}')
			}
			for id in orphaned_expr_ids {
				mut f := ast.Fmt{}
				src := f.expr(code_ast, ast.ExprId(id))
				eprintln('${indent}   expr[${id}] (${code_ast.exprs[id].type_name().all_after_last('.')}): ${src}')
			}
		}
	}
}

// collect_orphaned returns pool indices that does not appear in `touched` array.
// NOTE: `touched` may contain duplicates
fn collect_orphaned(touched []u32, pool_len u32) []u32 {
	mut orphaned := []u32{}
	mut j := 0
	for i := u32(1); i < pool_len; i++ {
		for j < touched.len && touched[j] < i {
			j++
		}
		if j >= touched.len || touched[j] != i {
			orphaned << i
		}
	}
	return orphaned
}
