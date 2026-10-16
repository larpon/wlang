// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w
$import w.ast

$if @d.time_cat || @d.time_all {
	$import time
}

struct ForeignLibUse {
	lib string
	pos w.Pos
}

fn (c &Cat) sanity_check_c_ffi_flags(code_ast &ast.Ast) {
	if c.env.backend != .c {
		return
	}
	used := []ForeignLibUse{@allocator: c.allocator}
	defer {
		used.free()
	}
	c.collect_foreign_libs(code_ast, code_ast.body, used)
	for _, m in c.facts.modules {
		c.collect_foreign_libs(m.code_ast, m.code_ast.body, used)
	}
	for _, u in used {
		flagged := false
		for _, f in c.facts.c_flags {
			if f.lib == u.lib {
				flagged = true
			}
		}
		if flagged {
			continue
		}
		c.error_type(code_ast, 'C target: `\$foreign` library `${u.lib}` is used but no C `\$flag` is set for it'@error,
			pos:     u.pos
			details: w.Details{
				text: 'add a `\$c ${u.lib} { ... }` block, e.g. `\$c ${u.lib} { \$flag .ld -l<name> }` (link) or `\$c ${u.lib} { #include <...> }`'
			}
		)
	}
}

fn (c &Cat) collect_foreign_libs(code_ast &ast.Ast, body []ast.StmtId, used []ForeignLibUse) {
	for _, sid in body {
		stmt := code_ast.stmt(sid)
		if stmt.kind != .decl {
			continue
		}
		if stmt.data.decl.foreign_lib != '' {
			add_foreign_lib(used, stmt.data.decl.foreign_lib, stmt.pos)
			continue
		}
		value := code_ast.expr(stmt.data.decl.value)
		if value.kind == .fn_expr && value.data.fn_.foreign_lib != '' {
			add_foreign_lib(used, value.data.fn_.foreign_lib, stmt.pos)
		}
	}
}

// add_foreign_lib records `lib` at `pos` if it is not recorded already.
fn add_foreign_lib(used []ForeignLibUse, lib string, pos w.Pos) {
	for _, u in used {
		if u.lib == lib {
			return
		}
	}
	used << ForeignLibUse{lib: lib, pos: pos}
}

fn (c &Cat) sanity_checks(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat sanity_checks took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.kind} "${code_ast.scope_id}")')
		}
	}

	// At this point all comptime_stmt/comptime_expr should have been resolved
	assert c.facts.stats.comptime.exprs() == u16(0)
	assert c.facts.stats.comptime.stmts() == u16(0)
	assert c.facts.stats.comptime.const_expr == u16(0)
	assert c.facts.stats.comptime.dyn_member_expr == u16(0)
	assert c.facts.stats.comptime.pending() == u16(0)

	// All defer stmts should have been rewritten by now
	assert c.facts.stats.defer.stmts() == u16(0)

	// ... and all desugaring nodes should have been rewritten/eaten by rewrite stages
	assert c.facts.stats.desugar.total() == u16(0), 'program AST has unconsumed desugar nodes: ${c.facts.stats.desugar}'

	// Check balances for every AST / module also
	for mod_alias, ast_stats in c.facts.ast_stats {
		assert ast_stats.comptime.pending() == u16(0), 'module "${mod_alias}" has unresolved comptime nodes: ${ast_stats.comptime}'
		assert ast_stats.defer.stmts() == u16(0), 'module "${mod_alias}" has unrewritten defer stmts'
		assert ast_stats.desugar.total() == u16(0), 'module "${mod_alias}" has unbalanced desugar nodes: ${ast_stats.desugar}'
	}

	for _, v in c.facts.scopes {
		assert !v.name.contains(w.c_unused_scope_id)
		assert !scope_has_segment(v.name, w.c_builtin_ident), 'facts.scopes should not contain any trace of "builtin" (key: ${v.name})'
		for _, object in v.objects {
			// Assert no Deferred types left in the type system.
			assert !c.types_reg.has_deferred(object.tid), 'scope "${v.name}" object "${object.ident}" has unresolved Deferred type: ${c.types_reg.ident(object.tid)}'
		}
	}

	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr.kind == .struct_init {
			// Check that all trailing struct `<deferred>` markers have been resolved
			assert expr.data.struct_ini.value != w.c_deferred_struct_type_ident, 'unresolved `${w.c_deferred_struct_type_ident}` in struct init at expr[${i}]'
			// All `...<expr>` spreads should have been expanded
			spread_left := false
			if _ := code_ast.spread_field(expr) {
				spread_left = true
			}
			assert !spread_left, 'left-over `${w.c_spread_init_key}` spread in `${expr.data.struct_ini.value}{...}` init at expr[${i}]'
		}
		if expr.kind == .call && expr.data.call.or_block != ast.c_nothing {
			block := code_ast.stmt(expr.data.call.or_block)
			if block.kind == .block {
				assert block.data.block.scope_id != '', 'expr[${i}] has empty scope_id. Did a rewrite pass mishandle something?'
			}
		}
		if expr.kind == .enum_value {
			assert false, 'expr[${i}] is an EnumValueExpr, it should have been rewritten by now...'
		}
		if expr.kind == .member {
			assert expr.data.ident.dyn_ident == ast.c_nothing, 'expr[${i}] is a dynamic member access `.\$(...)`, it should have been resolved by now...'
		}
		// TODO: for all node types that have `scope_id` both expr AND stmt, check that they contain no `w.c_unused_scope_id`...
	}

	assert !code_ast.has_errors()

	c.sanity_check_orphaned_nodes(code_ast)
}

// scope_has_segment returns `true` if dot separated `scope_id` has the segment `segment`.
// NOTE: the host splits the scope id (`k.split('.').contains(...)`), the port walks it allocation free.
fn scope_has_segment(scope_id string, segment string) bool {
	start := 0
	for i := 0; i <= int(scope_id.len); i++ {
		if i == int(scope_id.len) || scope_id[i] == u8(46) {
			if i - start == int(segment.len) {
				same := true
				for k := 0; k < int(segment.len); k++ {
					if scope_id[start + k] != segment[k] {
						same = false
						break
					}
				}
				if same {
					return true
				}
			}
			start = i + 1
		}
	}
	return false
}

// sanity_check_orphaned_nodes reports nodes (`code_ast.exprs`/`code_ast.stmts`) that the checker walk never touches.
// Such nodes are typically produced when the CAT replaces a node via `set_expr`/`set_stmt`, or when modules are
// merged in but only a subset of decls makes it into `code_ast.body`.
// NOTE: Some `MarkStmt`/`MarkExpr` nodes (e.g. `.deleted`) can be intentionally skipped.
// TODO: This is a way to see/mark unused nodes???! Let's maybe use that over the clumsy usage_collect some day??!
fn (c &Cat) sanity_check_orphaned_nodes(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat sanity_check_orphaned_nodes took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.kind} "${code_ast.scope_id}")')
		}
	}
	$if @d.dump_orphaned {
		touched_exprs := c.checker_state.touched_exprs.clone(c.allocator)
		touched_stmts := c.checker_state.touched_stmts.clone(c.allocator)
		touched_exprs.sort()
		touched_stmts.sort()
		orphaned_expr_ids := []int{@allocator: c.allocator}
		orphaned_stmt_ids := []int{@allocator: c.allocator}
		orphaned_exprs := collect_orphaned(touched_exprs, code_ast.exprs.len, c.allocator)
		for _, id in orphaned_exprs {
			if code_ast.exprs[id].kind == .mark {
				continue
			}
			orphaned_expr_ids << id
		}
		orphaned_stmts := collect_orphaned(touched_stmts, code_ast.stmts.len, c.allocator)
		for _, id in orphaned_stmts {
			if code_ast.stmts[id].kind == .mark {
				continue
			}
			orphaned_stmt_ids << id
		}
		if orphaned_expr_ids.len > 0 || orphaned_stmt_ids.len > 0 {
			total_exprs := code_ast.exprs.len - 1
			total_stmts := code_ast.stmts.len - 1
			eprintln('${c.wtrace.indent('!')} cat sanity_check_orphaned_nodes orphaned nodes: ${orphaned_expr_ids.len}/${total_exprs} expr(s), ${orphaned_stmt_ids.len}/${total_stmts} stmt(s)')
			indent := c.wtrace.indent('!')
			for _, id in orphaned_stmt_ids {
				eprintln('${indent}   stmt[${id}] (${ast.stmt_type_name(code_ast.stmts[id].kind)})')
			}
			for _, id in orphaned_expr_ids {
				eprintln('${indent}   expr[${id}] (${ast.expr_type_name(code_ast.exprs[id].kind)}): ${code_ast.expr_scope_string(c.types_reg, id, c.allocator)}')
			}
		}
	}
}

// collect_orphaned returns pool indices that does not appear in `touched` array.
// NOTE: `touched` may contain duplicates
fn collect_orphaned(touched []int, pool_len int, al mem.Allocator) []int {
	orphaned := []int{@allocator: al}
	j := 0
	for i := 1; i < pool_len; i++ {
		for j < touched.len && touched[j] < i {
			j++
		}
		if j >= touched.len || touched[j] != i {
			orphaned << i
		}
	}
	return orphaned
}
