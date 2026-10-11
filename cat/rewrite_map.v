// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.types
import w.bytecode as bc
import w.facts as _ { ScopeKey }

$if time_cat ? || time_all ? {
	import time
}

const c_tmp_for_map_prefix = '__for_map_'
const c_tmp_for_mlen_prefix = '__for_mlen_'
const c_tmp_for_midx_prefix = '__for_midx_'
const c_tmp_for_mkey_ptr_prefix = '__for_mkp_'
const c_tmp_for_mval_ptr_prefix = '__for_mvp_'

// rewrite_map_exprs desugars map syntax into builtin `map` struct operations:
//  `m := #{k: v, ...}` / `#[K]V{}` -> `m := __new_map(kb, vb, kk)` + `__map_mset(&k, &v)` calls
//  `m[k] = v`                      -> `__k := k; __v := v; __map_mset(&__k, &__v)`
//  `x := m[k]`                     -> `__k := k; __z := V{}; __r := __map_mget(&__k, &__z); x := *(&V(__r))`
fn (mut c Cat) rewrite_map_exprs(mut code_ast ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	c.rewrite_map_stmts(mut code_ast, mut code_ast.body)
}

fn (mut c Cat) rewrite_map_stmts(mut code_ast ast.AST, mut body []ast.StmtId) {
	mut new_body := []ast.StmtId{cap: body.len}

	mut outer_read_temps := c.rewrite.map_read_temps.clone()
	defer {
		c.rewrite.map_read_temps = outer_read_temps.move()
	}
	for stmt_id in body {
		c.rewrite.map_read_temps.clear()
		stmt := code_ast.stmt(stmt_id)
		match stmt {
			ast.DeclStmt {
				expr := code_ast.expr(stmt.value)
				if expr is ast.FnExpr {
					if expr.body != ast.c_nothing {
						fn_body_stmt := code_ast.stmt(expr.body)
						if fn_body_stmt is ast.BlockStmt {
							mut fn_body := fn_body_stmt.body.clone()
							c.rewrite_map_stmts(mut code_ast, mut fn_body)
							code_ast.set_stmt(expr.body, ast.BlockStmt{
								...fn_body_stmt
								body: fn_body
							})
						}
					}
					new_body << stmt_id
				} else if expr is ast.MapInitExpr {
					new_body << c.make_map_init_stmts(mut code_ast, stmt.ident, stmt.scope_id,
						expr.pos, expr)
				} else if expr is ast.IndexExpr && c.map_type_of(code_ast, expr.left) != none {
					mtype := c.map_type_of(code_ast, expr.left) or { types.Map{} }
					mut pre := c.extract_map_reads(mut code_ast, expr.left, stmt.scope_id)
					idx_norm := c.normalize_map_index_base(mut code_ast, mut pre, stmt.value,
						stmt.scope_id)
					new_body << pre
					base_norm := code_ast.expr(idx_norm.left)
					if base_norm is ast.IdentExpr {
						if idx_norm.or_block != ast.c_nothing {
							c.rewrite_map_block(mut code_ast, idx_norm.or_block)
						}
						new_body << c.make_map_get_stmts(mut code_ast, stmt.ident, idx_norm,
							mtype)
					} else {
						new_body << c.extract_map_reads(mut code_ast, stmt.value, stmt.scope_id)
						new_body << stmt_id
					}
				} else {
					new_body << c.extract_map_reads(mut code_ast, stmt.value, stmt.scope_id)
					new_body << stmt_id
				}
			}
			ast.ExprStmt {
				expr := code_ast.expr(stmt.expr)
				if expr is ast.AssignExpr {
					left := code_ast.expr(expr.left)
					if left is ast.IndexExpr {
						mut pre := c.extract_map_reads(mut code_ast, left.left, code_ast.scope_id)
						idx_norm := c.normalize_map_index_base(mut code_ast, mut pre,
							expr.left, code_ast.scope_id)
						if mtype := c.map_type_of(code_ast, idx_norm.left) {
							new_body << pre
							left_before := code_ast.expr(expr.left)
							new_body << c.extract_map_reads(mut code_ast, expr.right,
								code_ast.scope_id)
							assign2 := code_ast.expr(stmt.expr) as ast.AssignExpr
							left_after := code_ast.expr(assign2.left)
							left2 := if left_after is ast.IndexExpr {
								left_after
							} else {
								left_before as ast.IndexExpr
							}
							new_body << c.make_map_set_stmts(mut code_ast, left2, assign2.right,
								mtype)
							base := code_ast.expr(left2.left)
							if base is ast.IdentExpr {
								new_body << c.store_modified_copies_of_map_reads(mut code_ast,
									base, left.pos)
							}
							continue
						}
					}
				} else if expr is ast.IfExpr && expr.unwrap_ident != '' {
					// `if v := m[k] { }` -> `__k := k; if __map_exists(&m, &__k) { v := <get> ... }`
					cond := code_ast.expr(expr.cond)
					if cond is ast.IndexExpr {
						mut pre := c.extract_map_reads(mut code_ast, cond.left, code_ast.scope_id)
						idx_norm := c.normalize_map_index_base(mut code_ast, mut pre,
							expr.cond, code_ast.scope_id)
						if mtype := c.map_type_of(code_ast, idx_norm.left) {
							unwrapped := c.make_map_unwrap_if_stmts(mut code_ast, stmt.expr,
								expr, idx_norm, mtype)
							if unwrapped.len > 0 {
								new_body << pre
								new_body << unwrapped
								new_body << stmt_id
								continue
							}
						}
					}
				} else if expr is ast.CallExpr {
					// `m.delete(k)` -> `__k := k; __map_delete(&m, &__k)`
					callee := code_ast.expr(expr.callee)
					if callee is ast.MemberExpr && callee.ident == w.c_map_method_delete {
						if mtype := c.map_type_of(code_ast, callee.left) {
							new_body << c.make_map_delete_stmts(mut code_ast, expr, callee,
								mtype)
							continue
						}
					}
					// `m.free()` -> `__map_free(&m)`
					if callee is ast.MemberExpr && callee.ident == w.c_map_method_free {
						if _ := c.map_type_of(code_ast, callee.left) {
							new_body << c.make_map_free_stmts(mut code_ast, callee, expr.pos)
							continue
						}
					}
				}
				new_body << c.extract_map_reads(mut code_ast, stmt.expr, code_ast.scope_id)
				new_body << stmt_id
			}
			ast.ReturnStmt {
				if stmt.expr != ast.c_nothing {
					new_body << c.extract_map_reads(mut code_ast, stmt.expr, code_ast.scope_id)
				}
				new_body << stmt_id
			}
			ast.PrintStmt {
				new_body << c.extract_map_reads(mut code_ast, stmt.expr, code_ast.scope_id)
				new_body << stmt_id
			}
			ast.AssertStmt {
				new_body << c.extract_map_reads(mut code_ast, stmt.expr, code_ast.scope_id)
				new_body << c.extract_map_reads(mut code_ast, stmt.message, code_ast.scope_id)
				new_body << stmt_id
			}
			ast.ForStmt {
				c.rewrite_map_block(mut code_ast, stmt.body)
				if mtype := c.for_in_map_type(code_ast, stmt) {
					new_body << c.make_for_in_map_stmts(mut code_ast, stmt, mtype)
					continue
				}
				if stmt.style == .for && c.expr_has_map_ops(code_ast, stmt.incr) {
					c.error_type(mut code_ast, '(${@FILE_LINE}) currently map operations in a `for` loop increment is not supported. Increment in the loop body for now',
						pos: stmt.pos
					)
				}
				if stmt.style in [.while, .for]! && c.expr_has_map_ops(code_ast, stmt.cond) {
					new_body << c.rewrite_for_cond_map_stmts(mut code_ast, stmt_id, stmt)
					continue
				}
				new_body << stmt_id
			}
			ast.BlockStmt {
				mut nested := stmt.body.clone()
				c.rewrite_map_stmts(mut code_ast, mut nested)
				code_ast.set_stmt(stmt_id, ast.BlockStmt{
					...stmt
					body: nested
				})
				new_body << stmt_id
			}
			ast.ContextPushStmt {
				c.rewrite_map_block(mut code_ast, stmt.body)
				new_body << stmt_id
			}
			ast.DeferStmt {
				c.rewrite_map_block(mut code_ast, stmt.body)
				new_body << stmt_id
			}
			else {
				new_body << stmt_id
			}
		}
	}

	body.clear()
	body << new_body
}

fn (mut c Cat) extract_map_reads(mut code_ast ast.AST, expr_id ast.ExprId, scope_id string) []ast.StmtId {
	mut stmts := []ast.StmtId{}
	if expr_id == ast.c_nothing {
		return stmts
	}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.MapInitExpr {
			tmp := '__mlit_${c.rewrite.desugar_counter}'
			c.rewrite.desugar_counter++
			stmts << c.make_map_init_stmts(mut code_ast, tmp, scope_id, expr.pos, expr)
			code_ast.set_expr(expr_id, ast.IdentExpr{
				value:    tmp
				scope_id: scope_id
				pos:      expr.pos
			})
		}
		ast.IndexExpr {
			if expr.or_block != ast.c_nothing {
				c.rewrite_map_block(mut code_ast, expr.or_block)
			}
			stmts << c.extract_map_reads(mut code_ast, expr.index, scope_id)
			stmts << c.extract_map_reads(mut code_ast, expr.left, scope_id)
			idx := c.normalize_map_index_base(mut code_ast, mut stmts, expr_id, scope_id)
			if mtype := c.map_type_of(code_ast, idx.left) {
				target := code_ast.expr(idx.left)
				if target is ast.IdentExpr {
					share_key := c.map_read_temps_key(code_ast, target, idx)
					mut tmp := if k := share_key { c.rewrite.map_read_temps[k] } else { '' }
					if tmp == '' {
						tmp = '__mrd_${c.rewrite.desugar_counter}'
						c.rewrite.desugar_counter++
						stmts << c.make_map_get_stmts(mut code_ast, tmp, idx, mtype)
						if k := share_key {
							c.rewrite.map_read_temps[k] = tmp
						}
					}
					code_ast.set_expr(expr_id, ast.IdentExpr{
						value:    tmp
						scope_id: target.scope_id
						pos:      expr.pos
					})
				}
			}
		}
		ast.InfixExpr {
			// `k in m` / `k !in m` -> `__map_exists(&m, &__k)` (negated for `!in`).
			if expr.operator.kind in [.key_in, .not_in]! {
				infix := c.extract_in_operand(mut code_ast, mut stmts, expr_id, scope_id)
				if mtype := c.map_type_of(code_ast, infix.right) {
					stmts << c.make_map_exists_expr(mut code_ast, expr_id, infix, mtype)
					return stmts
				}
				// `x in a` / `x !in a` -> `__array_exists(&a, &__k, kind)` (negated for `!in`).
				// NOTE: literal/fixed arrays are desugared in `rewrite_in_array_exprs`...
				if atype := c.dyn_array_type_of(code_ast, infix.right) {
					stmts << c.make_array_exists_expr(mut code_ast, expr_id, infix, atype)
					return stmts
				}
			}
			mut expr_ids := [expr_id]
			mut leaf_id := expr.left
			for {
				leaf := code_ast.expr(leaf_id)
				if leaf !is ast.InfixExpr {
					break
				}
				inner := leaf as ast.InfixExpr
				if inner.operator.kind in [.key_in, .not_in]! {
					break
				}
				expr_ids << leaf_id
				leaf_id = inner.left
			}
			stmts << c.extract_map_reads(mut code_ast, leaf_id, scope_id)
			for i := expr_ids.len - 1; i >= 0; i-- {
				node_id := expr_ids[i]
				node := code_ast.expr(node_id) as ast.InfixExpr
				if node.operator.kind in [.and, .or]! {
					stmts << c.extract_logical_operand_map_reads(mut code_ast, node_id,
						node, scope_id)
				} else {
					stmts << c.extract_map_reads(mut code_ast, node.right, scope_id)
				}
			}
		}
		ast.PrefixExpr {
			stmts << c.extract_map_reads(mut code_ast, expr.right, scope_id)
		}
		ast.CastExpr {
			stmts << c.extract_map_reads(mut code_ast, expr.expr, scope_id)
		}
		ast.GroupExpr {
			stmts << c.extract_map_reads(mut code_ast, expr.expr, scope_id)
		}
		ast.AssignExpr {
			stmts << c.extract_map_reads(mut code_ast, expr.right, scope_id)
		}
		ast.CallExpr {
			stmts << c.extract_map_reads(mut code_ast, expr.callee, scope_id)
			for a in expr.args {
				stmts << c.extract_map_reads(mut code_ast, a, scope_id)
			}
			if expr.or_block != ast.c_nothing {
				c.rewrite_map_block(mut code_ast, expr.or_block)
			}
		}
		ast.StringInterLitExpr {
			for e in expr.expr_ids {
				stmts << c.extract_map_reads(mut code_ast, e, scope_id)
			}
		}
		ast.MemberExpr {
			stmts << c.extract_map_reads(mut code_ast, expr.left, scope_id)
		}
		ast.IfExpr {
			stmts << c.extract_map_reads(mut code_ast, expr.cond, scope_id)
			for ei in expr.elseif {
				stmts << c.extract_map_reads(mut code_ast, ei.cond, scope_id)
			}
			c.rewrite_map_in_if_expr(mut code_ast, expr)
		}
		ast.UnionOrStructInitExpr {
			for kv in expr.fields {
				stmts << c.extract_map_reads(mut code_ast, kv.value, scope_id)
			}
		}
		else {}
	}
	return stmts
}

// rewrite_map_in_if_expr rewrites map syntax in the `if/else if/else` body of `expr`.
fn (mut c Cat) rewrite_map_in_if_expr(mut code_ast ast.AST, expr ast.IfExpr) {
	mut branches := []ast.StmtId{cap: 1 + expr.elseif.len + 1}
	if expr.body != ast.c_nothing {
		branches << expr.body
	}
	for ei in expr.elseif {
		if ei.body != ast.c_nothing {
			branches << ei.body
		}
	}
	if expr.else != ast.c_nothing {
		branches << expr.else
	}
	c.rewrite_map_stmts(mut code_ast, mut branches)
}

// expr_has_map_ops returns `true` if `expr_id` contains map desugared syntax.
fn (c &Cat) expr_has_map_ops(code_ast &ast.AST, expr_id ast.ExprId) bool {
	if expr_id == ast.c_nothing {
		return false
	}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.MapInitExpr {
			return true
		}
		ast.IndexExpr {
			if c.map_type_of(code_ast, expr.left) != none {
				return true
			}
			return c.expr_has_map_ops(code_ast, expr.left)
				|| c.expr_has_map_ops(code_ast, expr.index)
		}
		ast.InfixExpr {
			if expr.operator.kind in [.key_in, .not_in]!
				&& c.map_type_of(code_ast, expr.right) != none {
				return true
			}
			return c.expr_has_map_ops(code_ast, expr.left)
				|| c.expr_has_map_ops(code_ast, expr.right)
		}
		ast.PrefixExpr {
			return c.expr_has_map_ops(code_ast, expr.right)
		}
		ast.CastExpr {
			return c.expr_has_map_ops(code_ast, expr.expr)
		}
		ast.GroupExpr {
			return c.expr_has_map_ops(code_ast, expr.expr)
		}
		ast.AssignExpr {
			return c.expr_has_map_ops(code_ast, expr.right)
		}
		ast.CallExpr {
			if c.expr_has_map_ops(code_ast, expr.callee) {
				return true
			}
			for a in expr.args {
				if c.expr_has_map_ops(code_ast, a) {
					return true
				}
			}
			return false
		}
		ast.UnionOrStructInitExpr {
			for kv in expr.fields {
				if c.expr_has_map_ops(code_ast, kv.value) {
					return true
				}
			}
			return false
		}
		else {
			return false
		}
	}
}

fn (mut c Cat) rewrite_map_block(mut code_ast ast.AST, block_id ast.StmtId) {
	block := code_ast.stmt(block_id)
	if block is ast.BlockStmt {
		mut nested := block.body.clone()
		c.rewrite_map_stmts(mut code_ast, mut nested)
		code_ast.set_stmt(block_id, ast.BlockStmt{
			...block
			body: nested
		})
	}
}

// rewrite_for_cond_map_stmts rewrites map syntax in `while`/`for` loop conditions.
fn (mut c Cat) rewrite_for_cond_map_stmts(mut code_ast ast.AST, for_id ast.StmtId, stmt ast.ForStmt) []ast.StmtId {
	pos := stmt.pos
	body_stmt := code_ast.stmt(stmt.body)
	if body_stmt !is ast.BlockStmt {
		return [for_id]
	}
	block := body_stmt as ast.BlockStmt
	scope_id := block.scope_id

	mut guard := c.extract_map_reads(mut code_ast, stmt.cond, scope_id)
	neg := ast_not(mut code_ast, stmt.cond, pos)
	brk := code_ast.make_stmt(ast.BreakStmt{ pos: pos, scope_id: scope_id })
	brk_block := code_ast.make_stmt(ast.BlockStmt{
		pos:       pos
		body:      [brk]
		is_scoped: false
		scope_id:  scope_id
	})
	if_expr := code_ast.make_expr(ast.IfExpr{ pos: pos, cond: neg, body: brk_block })
	guard << ast_expr_stmt(mut code_ast, if_expr, pos)

	mut new_body := guard.clone()
	new_body << block.body
	code_ast.set_stmt(stmt.body, ast.BlockStmt{
		...block
		body: new_body
	})

	true_lit := ast_literal(mut code_ast, .bool, 'true', pos)
	code_ast.set_stmt(for_id, ast.ForStmt{
		...stmt
		cond: true_lit
	})
	return [for_id]
}

// extract_logical_operand_map_reads extracts the map reads of `b` in `a && b` / `a || b` (`expr_id`).
fn (mut c Cat) extract_logical_operand_map_reads(mut code_ast ast.AST, expr_id ast.ExprId, expr ast.InfixExpr, scope_id string) []ast.StmtId {
	mut outer_read_temps := c.rewrite.map_read_temps.clone()
	right_stmts := c.extract_map_reads(mut code_ast, expr.right, scope_id)
	c.rewrite.map_read_temps = outer_read_temps.move()
	if right_stmts.len == 0 {
		return right_stmts
	}
	return c.make_logical_operand_stmts(mut code_ast, expr_id, expr, right_stmts, scope_id)
}

// make_logical_operand_stmts desugars `a && b` / `a || b` (`expr_id`) into `__mlog := a; if __mlog { <right_stmts>; __mlog = b }`.
fn (mut c Cat) make_logical_operand_stmts(mut code_ast ast.AST, expr_id ast.ExprId, expr ast.InfixExpr, right_stmts []ast.StmtId, scope_id string) []ast.StmtId {
	pos := expr.pos
	tmp := '__mlog_${c.rewrite.desugar_counter}'
	c.rewrite.desugar_counter++
	mut stmts := []ast.StmtId{cap: 2}
	stmts << ast_decl(mut code_ast, tmp, expr.left, scope_id, pos)
	c.upsert_var(scope_id, tmp, types.primitive(.bool).as_type()) or {
		c.error_type(mut code_ast, err.msg(), pos: pos)
	}
	mut body := right_stmts.clone()
	body << ast_expr_stmt(mut code_ast, ast_assign(mut code_ast, ast_ident(mut code_ast,
		tmp, scope_id, pos), expr.right, pos), pos)
	block := code_ast.make_stmt(ast.BlockStmt{
		pos:       pos
		body:      body
		is_scoped: false
		scope_id:  scope_id
	})
	cond := if expr.operator.kind == .and {
		ast_ident(mut code_ast, tmp, scope_id, pos)
	} else {
		ast_not(mut code_ast, ast_ident(mut code_ast, tmp, scope_id, pos), pos)
	}
	stmts << ast_expr_stmt(mut code_ast, code_ast.make_expr(ast.IfExpr{
		pos:  pos
		cond: cond
		body: block
	}), pos)
	code_ast.set_expr(expr_id, ast.IdentExpr{
		value:    tmp
		scope_id: scope_id
		pos:      pos
	})
	return stmts
}

// map_read_temps_key returns the statement key for `m[k]` read `idx` (intended for c.map_read_temps).
fn (c &Cat) map_read_temps_key(code_ast &ast.AST, target ast.IdentExpr, idx ast.IndexExpr) ?string {
	if idx.or_block != ast.c_nothing {
		return none
	}
	index := code_ast.expr(idx.index)
	return match index {
		ast.BasicLitExpr { '${target.scope_id}.${target.value}[${index.kind}:${index.value}]' }
		ast.IdentExpr { '${target.scope_id}.${target.value}[id:${index.value}]' }
		else { none }
	}
}

// map_type_of returns the `types.Map` of the variable referenced by `left_id`, or `none`.
fn (c &Cat) map_type_of(code_ast &ast.AST, left_id ast.ExprId) ?types.Map {
	left := code_ast.expr(left_id)
	if left is ast.IdentExpr {
		key := ScopeKey.from_id(left.scope_id)
		var_opt, _ := c.facts.find_var(left.value, key)
		if var_opt != none {
			t := c.facts.resolve_type(var_opt.type, key, alias: true)
			if t is types.Map {
				return t
			}
		}
		return none
	}
	// map at the end of a member/index (e.g. `p.prefix_lu[k]`, `k in obj.m`)
	if left is ast.MemberExpr || left is ast.IndexExpr {
		scope_id := c.expr_scope_id(code_ast, left_id) or { return none }
		key := ScopeKey.from_id(scope_id)
		t_raw := c.infer_type_from_expr(code_ast, key, left) or { return none }
		t := c.facts.resolve_type(t_raw, key, alias: true)
		if t is types.Map {
			return t
		}
	}
	return none
}

fn (mut c Cat) normalize_map_index_base(mut code_ast ast.AST, mut stmts []ast.StmtId, expr_id ast.ExprId, scope_id string) ast.IndexExpr {
	idx := code_ast.expr(expr_id) as ast.IndexExpr
	base := code_ast.expr(idx.left)
	if base is ast.IdentExpr {
		return idx
	}
	key := ScopeKey.from_id(scope_id)
	base_type := c.infer_type_from_expr(code_ast, key, base) or { return idx }
	rt := c.facts.resolve_type(base_type, key, alias: true)
	if rt !is types.Map {
		return idx
	}
	mtype := rt as types.Map
	tmp := '__mbase_${c.rewrite.desugar_counter}'
	c.rewrite.desugar_counter++
	stmts << ast_decl(mut code_ast, tmp, idx.left, scope_id, idx.pos)
	if base is ast.MemberExpr || base is ast.IndexExpr {
		c.rewrite.map_base_sources['${scope_id}.${tmp}'] = idx.left
	}
	c.upsert_var(scope_id, tmp, types.Type(types.Map{
		key_type:   c.map_concrete(mtype.key_type, key)
		value_type: c.map_concrete(mtype.value_type, key)
	})) or { c.error_type(mut code_ast, err.msg(), pos: idx.pos) }
	new_idx := ast.IndexExpr{
		...idx
		left: ast_ident(mut code_ast, tmp, scope_id, idx.pos)
	}
	code_ast.set_expr(expr_id, new_idx)
	return new_idx
}

// extract_in_operand extracts right side of map literal/member/index `x in <right>` / `x !in <right>` into a temp local.
fn (mut c Cat) extract_in_operand(mut code_ast ast.AST, mut stmts []ast.StmtId, expr_id ast.ExprId, scope_id string) ast.InfixExpr {
	infix := code_ast.expr(expr_id) as ast.InfixExpr
	right := code_ast.expr(infix.right)
	if right is ast.MapInitExpr {
		stmts << c.extract_map_reads(mut code_ast, infix.right, scope_id)
		return infix
	}
	if right !is ast.MemberExpr && right !is ast.IndexExpr {
		return infix
	}
	key := ScopeKey.from_id(scope_id)
	t := c.infer_type_from_expr(code_ast, key, right) or { return infix }
	rt := c.map_concrete(t, key)
	if (rt !is types.Map && rt !is types.Array) || rt.refs() > 0 {
		return infix
	}
	stmts << c.extract_map_reads(mut code_ast, infix.right, scope_id)
	tmp := '__in_rhs_${c.rewrite.desugar_counter}'
	c.rewrite.desugar_counter++
	stmts << ast_decl(mut code_ast, tmp, infix.right, scope_id, infix.pos)
	c.upsert_var(scope_id, tmp, rt) or { c.error_type(mut code_ast, err.msg(), pos: infix.pos) }
	new_infix := ast.InfixExpr{
		...infix
		right: ast_ident(mut code_ast, tmp, scope_id, infix.pos)
	}
	code_ast.set_expr(expr_id, new_infix)
	return new_infix
}

// map_field_bytes returns the native byte size used to store a key/value of (resolved) type `rt`.
// map_field_bytes returns the native (C-ABI) byte size of a key or value.
// VM and C backends store them in C-ABI layout style
fn (c &Cat) map_field_bytes(rt types.Type) int {
	if rt is types.String {
		return c.layout.size_of(rt)
	}
	if wt := rt.native_scalar_wtype() {
		return c.layout.size_of(types.primitive(wt))
	}
	return c.c_inline_size(rt)
}

fn (c &Cat) c_inline_size(rt types.Type) int {
	return c.layout.size_of(c.c_concrete_type(rt))
}

// c_concrete_type returns `rt` in its C form.
// So (nested) `Array`/`Map` types are replaced by the builtin `array`/`map` *struct* types that cgen currently embed
// by value. Without this, `size_of` is wrong for array/map fields.
fn (c &Cat) c_concrete_type(rt types.Type) types.Type {
	gkey := ScopeKey.from_id(w.c_global_ident)
	// Substitute after resolving so alias/reference resolving *to* an `[]T`/`#[K]V` is replaced by builtin struct too...
	resolved := c.c_builtin_struct_for(c.facts.resolve_type(rt, gkey,
		nested: true
		alias:  true
		ptr:    false
	), gkey)
	match resolved {
		types.Struct {
			mut fields := []types.Field{cap: resolved.fields.len}
			for fld in resolved.fields {
				fields << types.Field{
					ident:        fld.ident
					type:         c.c_concrete_field_type(fld.type)
					default_expr: fld.default_expr
				}
			}
			return types.Type(types.Struct{
				ident:      resolved.ident
				scope_id:   resolved.scope_id
				is_foreign: resolved.is_foreign
				fields:     fields
				refs:       resolved.refs
			})
		}
		types.Union {
			mut fields := []types.Field{cap: resolved.fields.len}
			for fld in resolved.fields {
				fields << types.Field{
					ident:        fld.ident
					type:         c.c_concrete_field_type(fld.type)
					default_expr: fld.default_expr
				}
			}
			return types.Type(types.Union{
				ident:      resolved.ident
				scope_id:   resolved.scope_id
				is_foreign: resolved.is_foreign
				fields:     fields
				refs:       resolved.refs
			})
		}
		types.FixedArray {
			return types.Type(types.FixedArray{
				value_type: c.c_concrete_field_type(resolved.value_type)
				len:        resolved.len
				len_expr:   resolved.len_expr
				refs:       resolved.refs
			})
		}
		else {}
	}
	return resolved
}

fn (c &Cat) c_builtin_struct_for(t types.Type, gkey ScopeKey) types.Type {
	if t is types.Map && t.refs == 0 {
		st, _ := c.facts.find_type(w.c_builtin_map_ident, gkey)
		if s := st {
			return c.facts.resolve_type(s, gkey, nested: true, alias: true, ptr: false)
		}
	} else if t is types.Array && t.refs == 0 {
		st, _ := c.facts.find_type(w.c_builtin_array_ident, gkey)
		if s := st {
			return c.facts.resolve_type(s, gkey, nested: true, alias: true, ptr: false)
		}
	}
	return t
}

fn (c &Cat) c_concrete_field_type(ft types.Type) types.Type {
	if ft.is_ref() {
		return ft
	}
	if ft is types.Array || ft is types.Map || ft is types.Struct || ft is types.Union
		|| ft is types.FixedArray {
		return c.c_concrete_type(ft)
	}
	return ft
}

// map_key_kind returns the `key_kind` tag for `__new_map` given the (resolved) key type.
fn (c &Cat) map_key_kind(rt types.Type) int {
	if rt is types.String {
		return w.c_map_key_kind_string
	}
	return w.c_map_key_kind_int
}

fn (mut c Cat) check_map_kv_types(mut code_ast ast.AST, key_c types.Type, val_c types.Type, pos w.Pos) bool {
	if !c.rewrite.is_comptime_compile {
		if d := key_c.first_deferred(ignore_poly_args: true) {
			c.error_type(mut code_ast, 'unknown map key type `${d.ident}`', pos: pos)
			return false
		}
		if d := val_c.first_deferred(ignore_poly_args: true) {
			c.error_type(mut code_ast, 'unknown map value type `${d.ident}`', pos: pos)
			return false
		}
	}
	if key_c.is_ref() {
		c.error_type(mut code_ast, '(${@FILE_LINE}) map keys of reference type ("${key_c.ident()}") are not supported',
			pos: pos
		)
		return false
	}
	return true
}

fn (c &Cat) map_key_store_type(key_c types.Type, key ScopeKey) types.Type {
	resolved := c.facts.resolve_type(key_c, key, alias: true)
	if resolved is types.Enum {
		// enum map keys use their integer value
		return types.Type(types.primitive(resolved.as_type))
	}
	return key_c
}

fn (mut c Cat) map_key_store(mut code_ast ast.AST, key_expr ast.ExprId, key_c types.Type, scope_id string, pos w.Pos) (ast.ExprId, types.Type) {
	key := ScopeKey.from_id(scope_id)
	store := c.map_key_store_type(key_c, key)
	if store.ident() != key_c.ident() {
		return ast_cast(mut code_ast, store, key_expr, pos), store
	}
	return key_expr, key_c
}

// make_map_init_stmts desugars a `MapInitExpr` decl into a `__new_map` call + `.set` calls.
fn (mut c Cat) make_map_init_stmts(mut code_ast ast.AST, map_ident string, scope_id string, pos w.Pos, expr ast.MapInitExpr) []ast.StmtId {
	c.facts.stats.desugar.map_init_expr--
	key := ScopeKey.from_id(scope_id)
	mut key_type := expr.key_type
	mut value_type := expr.value_type
	if expr.kv_exprs.len > 0 && key_type.is_unknown() {
		kv := expr.kv_exprs[0]
		if kt := c.infer_type_from_expr(code_ast, key, code_ast.expr(kv.key)) {
			key_type = kt
		}
		if vt := c.infer_type_from_expr(code_ast, key, code_ast.expr(kv.value)) {
			value_type = vt
		}
	}
	key_c := c.map_concrete(key_type, key)
	val_c := c.map_concrete(value_type, key)
	if !c.check_map_kv_types(mut code_ast, key_c, val_c, pos) {
		return []ast.StmtId{}
	}
	key_store := c.map_key_store_type(key_c, key)
	kb := c.map_field_bytes(key_store)
	vb := c.map_field_bytes(val_c)
	kk := c.map_key_kind(key_store)

	mut stmts := []ast.StmtId{cap: 1 + expr.kv_exprs.len * 3}

	mut new_args := [
		c.make_type_size_expr(mut code_ast, key_store, kb, pos),
		c.make_type_size_expr(mut code_ast, val_c, vb, pos),
		ast_literal(mut code_ast, .integer, '${kk}', pos),
	]
	new_fn := if expr.allocator != ast.c_nothing {
		new_args << expr.allocator
		w.c_builtin_map_new_alloc_fn
	} else {
		w.c_builtin_map_new_fn
	}
	call := ast_fn_call(mut code_ast, new_fn, new_args, scope_id, pos)
	stmts << ast_decl(mut code_ast, map_ident, call, scope_id, pos)

	c.upsert_var(scope_id, map_ident, types.Type(types.Map{
		key_type:   key_c
		value_type: val_c
	})) or { c.error_type(mut code_ast, err.msg(), pos: pos) }

	for kv in expr.kv_exprs {
		stmts << c.make_map_set_pair(mut code_ast, map_ident, kv.key, kv.value, key_c,
			val_c, scope_id, pos)
	}
	return stmts
}

// make_map_set_stmts desugars `m[k] = v` into temp decls + `__map_mset(&k, &v)`.
fn (mut c Cat) make_map_set_stmts(mut code_ast ast.AST, idx ast.IndexExpr, value_expr ast.ExprId, mtype types.Map) []ast.StmtId {
	target := code_ast.expr(idx.left)
	if target is ast.IdentExpr {
		scope_id := target.scope_id
		key := ScopeKey.from_id(scope_id)
		key_c := c.map_concrete(mtype.key_type, key)
		val_c := c.map_concrete(mtype.value_type, key)
		if !c.check_map_kv_types(mut code_ast, key_c, val_c, idx.pos) {
			return []ast.StmtId{}
		}
		return c.make_map_set_pair(mut code_ast, target.value, idx.index, value_expr,
			key_c, val_c, scope_id, idx.pos)
	}
	return []ast.StmtId{}
}

// make_map_set_pair generates `__k := key; __v := value; __map_mset(&__k, &__v)`.
fn (mut c Cat) make_map_set_pair(mut code_ast ast.AST, map_ident string, key_expr ast.ExprId, value_expr ast.ExprId, key_type types.Type, value_type types.Type, scope_id string, pos w.Pos) []ast.StmtId {
	mut stmts := []ast.StmtId{cap: 3}

	stmts << c.extract_map_reads(mut code_ast, key_expr, scope_id)
	key_expr_s, key_type_s := c.map_key_store(mut code_ast, key_expr, key_type, scope_id,
		pos)
	k_ident := '__mset_k_${c.rewrite.desugar_counter}'
	c.rewrite.desugar_counter++
	stmts << ast_decl(mut code_ast, k_ident, key_expr_s, scope_id, pos)
	c.upsert_var(scope_id, k_ident, key_type_s) or {
		c.error_type(mut code_ast, err.msg(), pos: pos)
	}

	stmts << c.extract_map_reads(mut code_ast, value_expr, scope_id)
	v_ident := '__mset_v_${c.rewrite.desugar_counter}'
	c.rewrite.desugar_counter++
	stmts << ast_decl(mut code_ast, v_ident, value_expr, scope_id, pos)
	c.upsert_var(scope_id, v_ident, value_type) or {
		c.error_type(mut code_ast, err.msg(), pos: pos)
	}

	addr_m := ast_addr_of(mut code_ast, ast_ident(mut code_ast, map_ident, scope_id, pos),
		pos)
	addr_k := ast_addr_of(mut code_ast, ast_ident(mut code_ast, k_ident, scope_id, pos),
		pos)
	addr_v := ast_addr_of(mut code_ast, ast_ident(mut code_ast, v_ident, scope_id, pos),
		pos)
	call := ast_fn_call(mut code_ast, w.c_builtin_map_set_fn, [addr_m, addr_k, addr_v],
		scope_id, pos)
	stmts << ast_expr_stmt(mut code_ast, call, pos)
	return stmts
}

// store_modified_copies_of_map_reads returns the statements storing modified copies of all map reads of `m[k1]...[kn] = v`.
fn (mut c Cat) store_modified_copies_of_map_reads(mut code_ast ast.AST, inner ast.IdentExpr, pos w.Pos) []ast.StmtId {
	mut stmts := []ast.StmtId{}
	mut val_ident := inner.value
	mut val_scope_id := inner.scope_id
	for {
		elem := c.rewrite.map_elem_temps['${val_scope_id}.${val_ident}'] or { break }
		stmts << c.store_modified_copy_of_map_elem(mut code_ast, elem, val_ident, pos)
		val_ident = elem.map_ident
		val_scope_id = elem.scope_id
	}
	stmts << c.store_modified_copy_of_map_base(mut code_ast, val_ident, val_scope_id,
		pos)

	if base_src := c.rewrite.map_base_sources['${val_scope_id}.${val_ident}'] {
		if root := map_member_root(code_ast, base_src) {
			if '${root.scope_id}.${root.value}' in c.rewrite.map_elem_temps {
				stmts << c.store_modified_copies_of_map_reads(mut code_ast, root, pos)
			}
		}
	}
	return stmts
}

// map_member_root returns the variable of `x` or `x.f1...fn` (`expr_id`), or `none`.
fn map_member_root(code_ast &ast.AST, expr_id ast.ExprId) ?ast.IdentExpr {
	expr := code_ast.expr(expr_id)
	return match expr {
		ast.IdentExpr { expr }
		ast.MemberExpr { map_member_root(code_ast, expr.left) }
		else { none }
	}
}

// store_modified_copy_of_map_base returns `x.f = ident` if `ident` is a copy of the map `x.f` (`__mbase`).
fn (mut c Cat) store_modified_copy_of_map_base(mut code_ast ast.AST, ident string, scope_id string, pos w.Pos) []ast.StmtId {
	base_src := c.rewrite.map_base_sources['${scope_id}.${ident}'] or { return []ast.StmtId{} }
	wb_left := code_ast.copy_expr_from(&code_ast, base_src)
	wb_rhs := ast_ident(mut code_ast, ident, scope_id, pos)
	wb_id := ast_assign(mut code_ast, wb_left, wb_rhs, pos)
	wb := code_ast.expr(wb_id) as ast.AssignExpr
	if stmts := c.desugar_array_index_assign(mut code_ast, wb) {
		return stmts
	}
	return [ast_expr_stmt(mut code_ast, wb_id, pos)]
}

// store_modified_copy_of_map_elem returns `__map_set(&m, &k, &val_ident)` storing the map element copy `val_ident`.
fn (mut c Cat) store_modified_copy_of_map_elem(mut code_ast ast.AST, t MapElemTemp, val_ident string, pos w.Pos) ast.StmtId {
	addr_m := ast_addr_of(mut code_ast, ast_ident(mut code_ast, t.map_ident, t.scope_id,
		pos), pos)
	addr_k := ast_addr_of(mut code_ast, ast_ident(mut code_ast, t.key_ident, t.scope_id,
		pos), pos)
	addr_v := ast_addr_of(mut code_ast, ast_ident(mut code_ast, val_ident, t.scope_id,
		pos), pos)
	call := ast_fn_call(mut code_ast, w.c_builtin_map_set_fn, [addr_m, addr_k, addr_v],
		t.scope_id, pos)
	return ast_expr_stmt(mut code_ast, call, pos)
}

// make_map_get_stmts desugars `x := m[k]` into:
//   `__k := k; __z := V{}; __r := __map_mget(&__k, &__z); x := *(&V(__r))`
fn (mut c Cat) make_map_get_stmts(mut code_ast ast.AST, x_ident string, idx ast.IndexExpr, mtype types.Map) []ast.StmtId {
	target := code_ast.expr(idx.left)
	if target is ast.IdentExpr {
		map_ident := target.value
		scope_id := target.scope_id
		pos := idx.pos
		key := ScopeKey.from_id(scope_id)
		key_c := c.map_concrete(mtype.key_type, key)
		val_c := c.map_concrete(mtype.value_type, key)
		if !c.check_map_kv_types(mut code_ast, key_c, val_c, pos) {
			return []ast.StmtId{}
		}

		mut stmts := []ast.StmtId{cap: 4}

		key_expr_s, key_c_s := c.map_key_store(mut code_ast, idx.index, key_c, scope_id,
			pos)
		k_ident := '__mget_k_${c.rewrite.desugar_counter}'
		c.rewrite.desugar_counter++
		stmts << ast_decl(mut code_ast, k_ident, key_expr_s, scope_id, pos)
		c.upsert_var(scope_id, k_ident, key_c_s) or {
			c.error_type(mut code_ast, err.msg(), pos: pos)
		}

		z_ident := '__mget_z_${c.rewrite.desugar_counter}'
		c.rewrite.desugar_counter++
		zexpr := c.make_type_default_expr(mut code_ast, val_c, scope_id)
		if c.has_init_without_allocator(code_ast, zexpr) {
			addr_m_a := ast_addr_of(mut code_ast, ast_ident(mut code_ast, map_ident, scope_id,
				pos), pos)
			alloc_call := ast_fn_call(mut code_ast, w.c_builtin_map_allocator_fn, [
				addr_m_a,
			], scope_id, pos)
			c.rewrite_init_allocators_in_expr(mut code_ast, zexpr, alloc_call)
		}
		stmts << c.extract_array_inits_from_expr(mut code_ast, zexpr, scope_id, bc.c_sizeof_value)
		stmts << c.extract_map_reads(mut code_ast, zexpr, scope_id)
		stmts << ast_decl(mut code_ast, z_ident, zexpr, scope_id, pos)
		c.upsert_var(scope_id, z_ident, val_c) or {
			c.error_type(mut code_ast, err.msg(), pos: pos)
		}

		r_ident := '__mget_r_${c.rewrite.desugar_counter}'
		c.rewrite.desugar_counter++
		addr_m := ast_addr_of(mut code_ast, ast_ident(mut code_ast, map_ident, scope_id,
			pos), pos)
		addr_k := ast_addr_of(mut code_ast, ast_ident(mut code_ast, k_ident, scope_id,
			pos), pos)
		addr_z := ast_addr_of(mut code_ast, ast_ident(mut code_ast, z_ident, scope_id,
			pos), pos)
		get_call := ast_fn_call(mut code_ast, w.c_builtin_map_get_fn, [addr_m, addr_k, addr_z],
			scope_id, pos)
		stmts << ast_decl(mut code_ast, r_ident, get_call, scope_id, pos)
		c.upsert_var(scope_id, r_ident, types.c_type_void.with_refs(1)) or {
			c.error_type(mut code_ast, err.msg(), pos: pos)
		}

		casted := ast_cast(mut code_ast, val_c.ref(), ast_ident(mut code_ast, r_ident,
			scope_id, pos), pos)
		deref := ast_value_deref(mut code_ast, casted, pos)
		mut value_id := deref
		if idx.or_block != ast.c_nothing {
			// `m[k] or { ... }` -> `x := if __map_exists(&m, &__k) { <get> } else { ... }`
			c.facts.stats.desugar.index_or_expr--
			addr_m_x := ast_addr_of(mut code_ast, ast_ident(mut code_ast, map_ident, scope_id,
				pos), pos)
			addr_k_x := ast_addr_of(mut code_ast, ast_ident(mut code_ast, k_ident, scope_id,
				pos), pos)
			exists_call := ast_fn_call(mut code_ast, w.c_builtin_map_exists_fn, [
				addr_m_x,
				addr_k_x,
			], scope_id, pos)
			body := code_ast.make_stmt(ast.BlockStmt{
				pos:       pos
				body:      [ast_expr_stmt(mut code_ast, deref, pos)]
				is_scoped: false
				scope_id:  scope_id
			})
			value_id = code_ast.make_expr(ast.IfExpr{
				pos:     pos
				is_expr: true
				cond:    exists_call
				body:    body
				else:    idx.or_block
			})
		}
		stmts << ast_decl(mut code_ast, x_ident, value_id, scope_id, pos)
		c.upsert_var(scope_id, x_ident, val_c) or {
			c.error_type(mut code_ast, err.msg(), pos: pos)
		}
		if idx.or_block == ast.c_nothing {
			c.rewrite.map_elem_temps['${scope_id}.${x_ident}'] = MapElemTemp{
				map_ident: map_ident
				key_ident: k_ident
				scope_id:  scope_id
			}
		}

		return stmts
	}
	return []ast.StmtId{}
}

// make_map_delete_stmts desugars `m.delete(k)` into `__k := k; __map_delete(&m, &__k)`.
fn (mut c Cat) make_map_delete_stmts(mut code_ast ast.AST, call ast.CallExpr, callee ast.MemberExpr, mtype types.Map) []ast.StmtId {
	mut stmts := []ast.StmtId{cap: 4}
	if code_ast.expr(callee.left) is ast.MemberExpr {
		stmts << c.extract_map_reads(mut code_ast, callee.left, code_ast.scope_id)
	}
	target := code_ast.expr(callee.left)
	scope_id := if target is ast.IdentExpr {
		target.scope_id
	} else if target is ast.MemberExpr {
		target.scope_id
	} else {
		c.error_type(mut code_ast, '`${w.c_map_method_delete}()` needs a map variable or field, assign the map to a variable first',
			pos: call.pos
		)
		return []ast.StmtId{}
	}
	if call.args.len > 0 {
		pos := call.pos
		key := ScopeKey.from_id(scope_id)
		key_c := c.map_concrete(mtype.key_type, key)

		key_expr := call.args.last()
		stmts << c.extract_map_reads(mut code_ast, key_expr, scope_id)
		key_expr_s, key_c_s := c.map_key_store(mut code_ast, key_expr, key_c, scope_id,
			pos)
		k_ident := '__mdel_k_${c.rewrite.desugar_counter}'
		c.rewrite.desugar_counter++
		stmts << ast_decl(mut code_ast, k_ident, key_expr_s, scope_id, pos)
		c.upsert_var(scope_id, k_ident, key_c_s) or {
			c.error_type(mut code_ast, err.msg(), pos: pos)
		}

		addr_m := ast_addr_of(mut code_ast, callee.left, pos)
		addr_k := ast_addr_of(mut code_ast, ast_ident(mut code_ast, k_ident, scope_id,
			pos), pos)
		del_call := ast_fn_call(mut code_ast, w.c_builtin_map_delete_fn, [addr_m, addr_k],
			scope_id, pos)
		stmts << ast_expr_stmt(mut code_ast, del_call, pos)

		if root := map_member_root(code_ast, callee.left) {
			if '${root.scope_id}.${root.value}' in c.rewrite.map_elem_temps {
				stmts << c.store_modified_copies_of_map_reads(mut code_ast, root, pos)
			}
		}
		return stmts
	}
	return []ast.StmtId{}
}

// make_map_free_stmts desugars `m.free()` into `__map_free(&m)`.
fn (mut c Cat) make_map_free_stmts(mut code_ast ast.AST, callee ast.MemberExpr, pos w.Pos) []ast.StmtId {
	target := code_ast.expr(callee.left)
	scope_id := if target is ast.IdentExpr {
		target.scope_id
	} else if target is ast.MemberExpr {
		target.scope_id
	} else {
		return []ast.StmtId{}
	}
	addr_m := ast_addr_of(mut code_ast, callee.left, pos)
	call := ast_fn_call(mut code_ast, w.c_builtin_map_free_fn, [addr_m], scope_id, pos)
	return [ast_expr_stmt(mut code_ast, call, pos)]
}

// make_map_exists_expr desugars a `k in m` / `k !in m` infix (at `expr_id`)
fn (mut c Cat) make_map_exists_expr(mut code_ast ast.AST, expr_id ast.ExprId, infix ast.InfixExpr, mtype types.Map) []ast.StmtId {
	mut stmts := []ast.StmtId{}
	map_target := code_ast.expr(infix.right)
	if map_target is ast.IdentExpr {
		map_ident := map_target.value
		map_scope := map_target.scope_id
		pos := infix.pos
		key := ScopeKey.from_id(map_scope)
		key_c := c.map_concrete(mtype.key_type, key)

		stmts << c.extract_map_reads(mut code_ast, infix.left, map_scope)
		key_expr_s, key_c_s := c.map_key_store(mut code_ast, infix.left, key_c, map_scope,
			pos)
		k_ident := '__mhas_k_${c.rewrite.desugar_counter}'
		c.rewrite.desugar_counter++
		stmts << ast_decl(mut code_ast, k_ident, key_expr_s, map_scope, pos)
		c.upsert_var(map_scope, k_ident, key_c_s) or {
			c.error_type(mut code_ast, err.msg(), pos: pos)
		}

		addr_m := ast_addr_of(mut code_ast, ast_ident(mut code_ast, map_ident, map_scope,
			pos), pos)
		addr_k := ast_addr_of(mut code_ast, ast_ident(mut code_ast, k_ident, map_scope,
			pos), pos)
		call := ast_fn_call(mut code_ast, w.c_builtin_map_exists_fn, [addr_m, addr_k],
			map_scope, pos)
		final := if infix.operator.kind == .not_in {
			ast_not(mut code_ast, call, pos)
		} else {
			call
		}
		c.facts.stats.desugar.in_expr--
		code_ast.delete_expr(infix.right)
		code_ast.set_expr(expr_id, code_ast.expr(final))
	}
	return stmts
}

fn (c &Cat) for_in_map_type(code_ast &ast.AST, stmt ast.ForStmt) ?types.Map {
	if stmt.style != .for_in_array || stmt.cond == ast.c_nothing {
		return none
	}
	if mtype := c.map_type_of(code_ast, stmt.cond) {
		return mtype
	}
	body_stmt := code_ast.stmt(stmt.body)
	scope_id := if body_stmt is ast.BlockStmt { body_stmt.scope_id } else { code_ast.scope_id }
	key := ScopeKey.from_id(scope_id)
	t := c.infer_type_from_expr(code_ast, key, code_ast.expr(stmt.cond)) or { return none }
	rt := c.facts.resolve_type(t, key, alias: true)
	if rt is types.Map {
		return rt
	}
	return none
}

// make_for_in_map_stmts desugars `for key, val in <map> { body }`.
fn (mut c Cat) make_for_in_map_stmts(mut code_ast ast.AST, stmt ast.ForStmt, mtype types.Map) []ast.StmtId {
	pos := stmt.pos
	scope_id := code_ast.scope_id

	if stmt.key_ident == '' {
		c.error_type(mut code_ast, '(${@FILE_LINE}) map iteration requires both a key and a value variable: `for k, v in m {}`. Use `_` for unused ones',
			pos: pos
		)
		return []ast.StmtId{}
	}
	for ident in [stmt.key_ident, stmt.ident]! {
		if ident != w.c_ignore_ident && code_ast.stmt(stmt.body).lookup_ident(code_ast, ident,
			ignore_decls: true
		) == none {
			c.error_type(mut code_ast, '(${@FILE_LINE}) `${ident}` is unused in the map loop body. Use `_` instead',
				pos: pos
			)
			return []ast.StmtId{}
		}
	}
	key := ScopeKey.from_id(scope_id)
	key_c := c.map_concrete(mtype.key_type, key)
	val_c := c.map_concrete(mtype.value_type, key)

	mut stmts := []ast.StmtId{cap: 3}
	// Handle `for k, v in #{...}`
	stmts << c.extract_map_reads(mut code_ast, stmt.cond, scope_id)

	// __for_map_N := <iterable>
	map_tmp := '${c_tmp_for_map_prefix}${c.rewrite.desugar_counter}'
	c.rewrite.desugar_counter++
	stmts << ast_decl(mut code_ast, map_tmp, stmt.cond, scope_id, pos)
	c.upsert_var(scope_id, map_tmp, types.Type(types.Map{
		key_type:   key_c
		value_type: val_c
	})) or { c.error_type(mut code_ast, err.msg(), pos: pos) }

	// __for_mlen_N := __map_kv_len(&__for_map_N)
	mlen_tmp := '${c_tmp_for_mlen_prefix}${c.rewrite.desugar_counter}'
	c.rewrite.desugar_counter++
	len_call := ast_fn_call(mut code_ast, w.c_builtin_map_kv_len_fn, [
		ast_addr_of(mut code_ast, ast_ident(mut code_ast, map_tmp, scope_id, pos), pos),
	], scope_id, pos)
	stmts << ast_decl(mut code_ast, mlen_tmp, len_call, scope_id, pos)
	c.upsert_var(scope_id, mlen_tmp, types.primitive(.int).as_type()) or {
		c.error_type(mut code_ast, err.msg(), pos: pos)
	}

	idx_ident := '${c_tmp_for_midx_prefix}${c.rewrite.desugar_counter}'
	c.rewrite.desugar_counter++
	mut original_body := []ast.StmtId{}
	mut body_scope_id := scope_id
	body_stmt := code_ast.stmt(stmt.body)
	body_scoped := if body_stmt is ast.BlockStmt {
		original_body = body_stmt.body.clone()
		body_scope_id = body_stmt.scope_id
		body_stmt.is_scoped
	} else {
		original_body = [stmt.body]
		false
	}

	mut new_body_stmts := []ast.StmtId{cap: original_body.len + 5}

	// if !__map_kv_has_index(&__for_map_N, __for_midx_N) { continue }
	has_call := ast_fn_call(mut code_ast, w.c_builtin_map_kv_has_index_fn, [
		ast_addr_of(mut code_ast, ast_ident(mut code_ast, map_tmp, body_scope_id, pos),
			pos),
		ast_ident(mut code_ast, idx_ident, body_scope_id, pos),
	], body_scope_id, pos)
	cont := code_ast.make_stmt(ast.ContinueStmt{ pos: pos, scope_id: body_scope_id })
	cont_block := code_ast.make_stmt(ast.BlockStmt{
		pos:       pos
		body:      [cont]
		is_scoped: false
		scope_id:  body_scope_id
	})
	guard := code_ast.make_expr(ast.IfExpr{
		pos:  pos
		cond: ast_not(mut code_ast, has_call, pos)
		body: cont_block
	})
	new_body_stmts << ast_expr_stmt(mut code_ast, guard, pos)

	if stmt.key_ident != w.c_ignore_ident {
		key_store := c.map_key_store_type(key_c, ScopeKey.from_id(body_scope_id))
		new_body_stmts << c.make_map_kv_bind_stmts(mut code_ast, stmt.key_ident, w.c_builtin_map_kv_key_fn,
			c_tmp_for_mkey_ptr_prefix, map_tmp, idx_ident, key_c, key_store, body_scope_id,
			pos)
	}
	if stmt.ident != w.c_ignore_ident {
		new_body_stmts << c.make_map_kv_bind_stmts(mut code_ast, stmt.ident, w.c_builtin_map_kv_value_fn,
			c_tmp_for_mval_ptr_prefix, map_tmp, idx_ident, val_c, val_c, body_scope_id,
			pos)
	}
	new_body_stmts << original_body

	new_block := code_ast.make_stmt(ast.BlockStmt{
		pos:       pos
		body:      new_body_stmts
		is_scoped: body_scoped
		scope_id:  body_scope_id
	})
	zero := ast_literal(mut code_ast, .integer, '0', pos)
	stmts << code_ast.make_stmt(ast.ForStmt{
		pos:   pos
		cond:  zero
		incr:  ast_ident(mut code_ast, mlen_tmp, scope_id, pos)
		body:  new_block
		style: .for_in_range
		ident: idx_ident
		label: stmt.label
	})
	return stmts
}

// make_map_kv_bind_stmts generates `__p := <kv_fn>(&<map_tmp>, <idx>); <ident> := *(&T(__p))`.
fn (mut c Cat) make_map_kv_bind_stmts(mut code_ast ast.AST, ident string, kv_fn string, tmp_prefix string, map_tmp string, idx_ident string, bind_type types.Type, storage_type types.Type, scope_id string, pos w.Pos) []ast.StmtId {
	mut stmts := []ast.StmtId{cap: 2}
	ptr_tmp := '${tmp_prefix}${c.rewrite.desugar_counter}'
	c.rewrite.desugar_counter++
	call := ast_fn_call(mut code_ast, kv_fn, [
		ast_addr_of(mut code_ast, ast_ident(mut code_ast, map_tmp, scope_id, pos), pos),
		ast_ident(mut code_ast, idx_ident, scope_id, pos),
	], scope_id, pos)
	stmts << ast_decl(mut code_ast, ptr_tmp, call, scope_id, pos)
	c.upsert_var(scope_id, ptr_tmp, types.c_type_void.with_refs(1)) or {
		c.error_type(mut code_ast, err.msg(), pos: pos)
	}
	casted := ast_cast(mut code_ast, storage_type.ref(), ast_ident(mut code_ast, ptr_tmp,
		scope_id, pos), pos)
	mut read := ast_value_deref(mut code_ast, casted, pos)
	if storage_type.ident() != bind_type.ident() {
		resolved := c.facts.resolve_type(bind_type, ScopeKey.from_id(scope_id), alias: true)
		// enum map keys use their integer value
		if resolved is types.Enum {
			i64_arg := ast_cast(mut code_ast, types.Type(types.primitive(.i64)), read,
				pos)
			read = ast_fn_call(mut code_ast, enum_cast_fn_ident(resolved.ident), [
				i64_arg,
			], scope_id, pos)
		}
	}
	stmts << ast_decl(mut code_ast, ident, read, scope_id, pos)
	return stmts
}

// make_map_unwrap_if_stmts desugars `if v := m[k] { <body> } [else { ... }]` into an `__map_exists` condition.
fn (mut c Cat) make_map_unwrap_if_stmts(mut code_ast ast.AST, if_expr_id ast.ExprId, if_expr ast.IfExpr, idx ast.IndexExpr, mtype types.Map) []ast.StmtId {
	body_stmt := code_ast.stmt(if_expr.body)
	target := code_ast.expr(idx.left)
	if body_stmt !is ast.BlockStmt || target !is ast.IdentExpr {
		return []ast.StmtId{}
	}
	body := body_stmt as ast.BlockStmt
	body_scope := body.scope_id
	map_target := target as ast.IdentExpr
	map_ident := map_target.value
	scope_id := map_target.scope_id
	if body_scope == '' {
		return []ast.StmtId{}
	}
	pos := if_expr.pos
	key := ScopeKey.from_id(scope_id)
	key_c := c.map_concrete(mtype.key_type, key)
	val_c := c.map_concrete(mtype.value_type, key)
	if !c.check_map_kv_types(mut code_ast, key_c, val_c, pos) {
		return []ast.StmtId{}
	}

	// `__mif_k := k` *infront* of `if`
	mut stmts := []ast.StmtId{cap: 2}
	key_expr_s, key_c_s := c.map_key_store(mut code_ast, idx.index, key_c, scope_id, pos)
	k_ident := '__mif_k_${c.rewrite.desugar_counter}'
	c.rewrite.desugar_counter++
	stmts << ast_decl(mut code_ast, k_ident, key_expr_s, scope_id, pos)
	c.upsert_var(scope_id, k_ident, key_c_s) or { c.error_type(mut code_ast, err.msg(), pos: pos) }

	// `v := *&V(__map_get(&m, &__mif_k, &__mif_z))` (at top of body)
	mut body_stmts := []ast.StmtId{cap: body.body.len + 3}
	z_ident := '__mif_z_${c.rewrite.desugar_counter}'
	c.rewrite.desugar_counter++
	zexpr := c.make_type_default_expr(mut code_ast, val_c, body_scope)
	body_stmts << c.extract_array_inits_from_expr(mut code_ast, zexpr, body_scope, bc.c_sizeof_value)
	body_stmts << ast_decl(mut code_ast, z_ident, zexpr, body_scope, pos)
	c.upsert_var(body_scope, z_ident, val_c) or { c.error_type(mut code_ast, err.msg(), pos: pos) }

	r_ident := '__mif_r_${c.rewrite.desugar_counter}'
	c.rewrite.desugar_counter++
	get_call := ast_fn_call(mut code_ast, w.c_builtin_map_get_fn, [
		ast_addr_of(mut code_ast, ast_ident(mut code_ast, map_ident, body_scope, pos),
			pos),
		ast_addr_of(mut code_ast, ast_ident(mut code_ast, k_ident, body_scope, pos), pos),
		ast_addr_of(mut code_ast, ast_ident(mut code_ast, z_ident, body_scope, pos), pos),
	], body_scope, pos)
	body_stmts << ast_decl(mut code_ast, r_ident, get_call, body_scope, pos)
	c.upsert_var(body_scope, r_ident, types.c_type_void.with_refs(1)) or {
		c.error_type(mut code_ast, err.msg(), pos: pos)
	}

	casted := ast_cast(mut code_ast, val_c.ref(), ast_ident(mut code_ast, r_ident, body_scope,
		pos), pos)
	body_stmts << ast_decl(mut code_ast, if_expr.unwrap_ident, ast_value_deref(mut code_ast,
		casted, pos), body_scope, pos)
	c.upsert_var(body_scope, if_expr.unwrap_ident, val_c) or {
		c.error_type(mut code_ast, err.msg(), pos: pos)
	}
	body_stmts << body.body
	code_ast.set_stmt(if_expr.body, ast.BlockStmt{
		...body
		body: body_stmts
	})

	exists_call := ast_fn_call(mut code_ast, w.c_builtin_map_exists_fn, [
		ast_addr_of(mut code_ast, ast_ident(mut code_ast, map_ident, scope_id, pos), pos),
		ast_addr_of(mut code_ast, ast_ident(mut code_ast, k_ident, scope_id, pos), pos),
	], scope_id, pos)
	new_if := ast.IfExpr{
		...if_expr
		cond:         exists_call
		unwrap_ident: ''
	}
	code_ast.set_expr(if_expr_id, new_if)
	c.rewrite_map_in_if_expr(mut code_ast, new_if)
	return stmts
}
