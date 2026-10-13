// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// Port of the host's `cat/rewrite_map.v`.
$import w
$import w.ast
$import w.bytecode
$import w.types

$if @d.time_cat || @d.time_all {
	$import time
}

// c_tmp_for_map_prefix and friends name the `for k, v in m` desugar temporaries.
c_tmp_for_map_prefix :: '__for_map_'
c_tmp_for_mlen_prefix :: '__for_mlen_'
c_tmp_for_midx_prefix :: '__for_midx_'
c_tmp_for_mkey_ptr_prefix :: '__for_mkp_'
c_tmp_for_mval_ptr_prefix :: '__for_mvp_'

fn append_stmts(dst []ast.StmtId, src []ast.StmtId) {
	for _, id in src {
		dst << id
	}
}

fn move_stmts(dst []ast.StmtId, src []ast.StmtId) {
	append_stmts(dst, src)
	src.free()
}

// rewrite_map_exprs desugars map syntax into builtin `map` struct operations:
//  `m := #{k: v, ...}` / `#[K]V{}` -> `m := __new_map(kb, vb, kk)` + `__map_mset(&k, &v)` calls
//  `m[k] = v`                      -> `__k := k; __v := v; __map_mset(&__k, &__v)`
//  `x := m[k]`                     -> `__k := k; __z := V{}; __r := __map_mget(&__k, &__z); x := *(&V(__r))`
fn (c &Cat) rewrite_map_exprs(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat rewrite_map_exprs took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	body := code_ast.body
	code_ast.body = c.rewrite_map_stmts(code_ast, body)
	body.free()
}

fn (c &Cat) rewrite_map_stmts(code_ast &ast.Ast, body []ast.StmtId) []ast.StmtId {
	new_body := []ast.StmtId{cap: body.len, @allocator: c.allocator}
	outer_read_temps := c.rewrite_state.map_read_temps
	c.rewrite_state.map_read_temps = #[string]string{@allocator: c.allocator}
	defer {
		c.rewrite_state.map_read_temps.free()
		c.rewrite_state.map_read_temps = outer_read_temps
	}
	for _, stmt_id in body {
		c.rewrite_state.map_read_temps.clear()
		stmt := code_ast.stmt(stmt_id)
		if stmt.kind == .decl {
			c.rewrite_map_decl_stmt(code_ast, new_body, stmt_id, stmt)
			continue
		}
		if stmt.kind == .expr_stmt {
			if c.rewrite_map_expr_stmt(code_ast, new_body, stmt_id, stmt) {
				continue
			}
			move_stmts(new_body, c.extract_map_reads(code_ast, stmt.data.es.expr, code_ast.scope_id))
			new_body << stmt_id
			continue
		}
		if stmt.kind == .return_stmt {
			if stmt.data.es.expr != ast.c_nothing {
				move_stmts(new_body, c.extract_map_reads(code_ast, stmt.data.es.expr, code_ast.scope_id))
			}
			new_body << stmt_id
			continue
		}
		if stmt.kind == .print_stmt {
			move_stmts(new_body, c.extract_map_reads(code_ast, stmt.data.print.expr, code_ast.scope_id))
			new_body << stmt_id
			continue
		}
		if stmt.kind == .assert_stmt {
			move_stmts(new_body, c.extract_map_reads(code_ast, stmt.data.es.expr, code_ast.scope_id))
			move_stmts(new_body, c.extract_map_reads(code_ast, stmt.data.es.message, code_ast.scope_id))
			new_body << stmt_id
			continue
		}
		if stmt.kind == .for_stmt {
			c.rewrite_map_block(code_ast, stmt.data.for_.stmt_body)
			mtype := c.for_in_map_type(code_ast, stmt) or { 0 }
			if mtype > 0 {
				move_stmts(new_body, c.make_for_in_map_stmts(code_ast, stmt, mtype))
				continue
			}
			if stmt.data.for_.style == .for && c.expr_has_map_ops(code_ast, stmt.data.for_.incr) {
				c.error_type(code_ast, '(${@code.file}:${@code.line}) currently map operations in a `for` loop increment is not supported. Increment in the loop body for now'@error,
					pos: stmt.pos
				)
			}
			is_cond_loop := stmt.data.for_.style == .while || stmt.data.for_.style == .for
			if is_cond_loop && c.expr_has_map_ops(code_ast, stmt.data.for_.cond) {
				move_stmts(new_body, c.rewrite_for_cond_map_stmts(code_ast, stmt_id, stmt))
				continue
			}
			new_body << stmt_id
			continue
		}
		if stmt.kind == .block {
			nested := stmt.data.block.body
			rewritten := c.rewrite_map_stmts(code_ast, nested)
			code_ast.set_stmt(stmt_id, ast.Stmt{
				kind: .block
				pos:  stmt.pos
				data: ast.StmtData{
					block: ast.BlockData{
						is_scoped: stmt.data.block.is_scoped
						scope_id:  stmt.data.block.scope_id
						body:      rewritten
					}
				}
			})
			new_body << stmt_id
			continue
		}
		if stmt.kind == .context_push || stmt.kind == .defer_stmt {
			c.rewrite_map_block(code_ast, stmt.data.defer_.stmt_body)
			new_body << stmt_id
			continue
		}
		new_body << stmt_id
	}
	return new_body
}

// rewrite_map_decl_stmt handles the `DeclStmt` arm of `rewrite_map_stmts`.
fn (c &Cat) rewrite_map_decl_stmt(code_ast &ast.Ast, new_body []ast.StmtId, stmt_id ast.StmtId, stmt ast.Stmt) {
	if stmt.data.decl.value == ast.c_nothing {
		new_body << stmt_id
		return
	}
	expr := code_ast.expr(stmt.data.decl.value)
	if expr.kind == .fn_expr {
		if expr.data.fn_.body != ast.c_nothing {
			c.rewrite_map_block(code_ast, expr.data.fn_.body)
		}
		new_body << stmt_id
		return
	}
	if expr.kind == .map_init {
		move_stmts(new_body, c.make_map_init_stmts(code_ast, stmt.data.decl.ident, stmt.data.decl.scope_id, expr.pos, expr))
		return
	}
	if expr.kind == .index {
		mtype := c.map_type_of(code_ast, expr.data.index.left) or { 0 }
		if mtype > 0 {
			pre := c.extract_map_reads(code_ast, expr.data.index.left, stmt.data.decl.scope_id)
			idx_norm := c.normalize_map_index_base(code_ast, pre, stmt.data.decl.value, stmt.data.decl.scope_id)
			move_stmts(new_body, pre)
			base_norm := code_ast.expr(idx_norm.data.index.left)
			if base_norm.kind == .ident {
				if idx_norm.data.index.or_block != ast.c_nothing {
					c.rewrite_map_block(code_ast, idx_norm.data.index.or_block)
				}
				move_stmts(new_body, c.make_map_get_stmts(code_ast, stmt.data.decl.ident, idx_norm, mtype))
			} else {
				move_stmts(new_body, c.extract_map_reads(code_ast, stmt.data.decl.value, stmt.data.decl.scope_id))
				new_body << stmt_id
			}
			return
		}
	}
	move_stmts(new_body, c.extract_map_reads(code_ast, stmt.data.decl.value, stmt.data.decl.scope_id))
	new_body << stmt_id
}

// rewrite_map_expr_stmt handles the `ExprStmt` arm of `rewrite_map_stmts`, returning `true`
// if it consumed the statement.
fn (c &Cat) rewrite_map_expr_stmt(code_ast &ast.Ast, new_body []ast.StmtId, stmt_id ast.StmtId, stmt ast.Stmt) bool {
	expr := code_ast.expr(stmt.data.es.expr)
	if expr.kind == .assign {
		left := code_ast.expr(expr.data.infix.left)
		if left.kind == .index {
			pre := c.extract_map_reads(code_ast, left.data.index.left, code_ast.scope_id)
			idx_norm := c.normalize_map_index_base(code_ast, pre, expr.data.infix.left, code_ast.scope_id)
			mtype := c.map_type_of(code_ast, idx_norm.data.index.left) or { 0 }
			if mtype > 0 {
				move_stmts(new_body, pre)
				left_before := code_ast.expr(expr.data.infix.left)
				move_stmts(new_body, c.extract_map_reads(code_ast, expr.data.infix.right, code_ast.scope_id))
				assign2 := code_ast.expr(stmt.data.es.expr)
				left_after := code_ast.expr(assign2.data.infix.left)
				left2 := if left_after.kind == .index { left_after } else { left_before }
				move_stmts(new_body, c.make_map_set_stmts(code_ast, left2, assign2.data.infix.right, mtype))
				base := code_ast.expr(left2.data.index.left)
				if base.kind == .ident {
					move_stmts(new_body, c.store_modified_copies_of_map_reads(code_ast, base, left.pos))
				}
				return true
			}
		}
		return false
	}
	if expr.kind == .if_expr && expr.data.if_.unwrap_ident != '' {
		// `if v := m[k] { }` -> `__k := k; if __map_exists(&m, &__k) { v := <get> ... }`
		cond := code_ast.expr(expr.data.if_.cond)
		if cond.kind == .index {
			pre := c.extract_map_reads(code_ast, cond.data.index.left, code_ast.scope_id)
			idx_norm := c.normalize_map_index_base(code_ast, pre, expr.data.if_.cond, code_ast.scope_id)
			mtype := c.map_type_of(code_ast, idx_norm.data.index.left) or { 0 }
			if mtype > 0 {
				unwrapped := c.make_map_unwrap_if_stmts(code_ast, stmt.data.es.expr, expr, idx_norm, mtype)
				if unwrapped.len > 0 {
					move_stmts(new_body, pre)
					move_stmts(new_body, unwrapped)
					new_body << stmt_id
					return true
				}
			}
		}
		return false
	}
	if expr.kind == .call {
		// `m.delete(k)` -> `__k := k; __map_delete(&m, &__k)`
		callee := code_ast.expr(expr.data.call.left)
		if callee.kind == .member && callee.data.ident.value == w.c_map_method_delete {
			mtype := c.map_type_of(code_ast, callee.data.ident.left) or { 0 }
			if mtype > 0 {
				move_stmts(new_body, c.make_map_delete_stmts(code_ast, expr, callee, mtype))
				return true
			}
		}
		// `m.free()` -> `__map_free(&m)`
		if callee.kind == .member && callee.data.ident.value == w.c_map_method_free {
			ftype := c.map_type_of(code_ast, callee.data.ident.left) or { 0 }
			if ftype > 0 {
				move_stmts(new_body, c.make_map_free_stmts(code_ast, callee, expr.pos))
				return true
			}
		}
	}
	return false
}

fn (c &Cat) extract_map_reads(code_ast &ast.Ast, expr_id ast.ExprId, scope_id string) []ast.StmtId {
	stmts := []ast.StmtId{@allocator: c.allocator}
	if expr_id == ast.c_nothing {
		return stmts
	}
	// NOTE: the host walks unconditionally; the port probes first, so map free code costs
	// no recursion - a long `a || b || ...` chain would otherwise walk one frame per term
	// and overflow the stack (`tests/parser/long_if_else_group_logic_stmt.w`)
	if !c.expr_has_map_ops(code_ast, expr_id) {
		return stmts
	}
	expr := code_ast.expr(expr_id)
	if expr.kind == .map_init {
		tmp := c.facts.intern('__mlit_${c.rewrite_state.desugar_counter}'@(c.allocator))
		c.rewrite_state.desugar_counter++
		move_stmts(stmts, c.make_map_init_stmts(code_ast, tmp, scope_id, expr.pos, expr))
		code_ast.set_expr(expr_id, ast.Expr{
			kind: .ident
			pos:  expr.pos
			data: ast.ExprData{
				ident: ast.IdentData{
					value:    tmp
					scope_id: scope_id
				}
			}
		})
		return stmts
	}
	if expr.kind == .index {
		if expr.data.index.or_block != ast.c_nothing {
			c.rewrite_map_block(code_ast, expr.data.index.or_block)
		}
		move_stmts(stmts, c.extract_map_reads(code_ast, expr.data.index.right, scope_id))
		move_stmts(stmts, c.extract_map_reads(code_ast, expr.data.index.left, scope_id))
		idx := c.normalize_map_index_base(code_ast, stmts, expr_id, scope_id)
		mtype := c.map_type_of(code_ast, idx.data.index.left) or { 0 }
		if mtype > 0 {
			target := code_ast.expr(idx.data.index.left)
			if target.kind == .ident {
				share_key := c.map_read_temps_key(code_ast, target, idx)
				tmp := ''
				if share_key != '' && share_key in c.rewrite_state.map_read_temps {
					tmp = c.rewrite_state.map_read_temps[share_key]
				}
				if tmp == '' {
					tmp = c.facts.intern('__mrd_${c.rewrite_state.desugar_counter}'@(c.allocator))
					c.rewrite_state.desugar_counter++
					move_stmts(stmts, c.make_map_get_stmts(code_ast, tmp, idx, mtype))
					if share_key != '' {
						c.rewrite_state.map_read_temps[share_key] = tmp
					}
				}
				code_ast.set_expr(expr_id, ast.Expr{
					kind: .ident
					pos:  expr.pos
					data: ast.ExprData{
						ident: ast.IdentData{
							value:    tmp
							scope_id: target.data.ident.scope_id
						}
					}
				})
			}
		}
		return stmts
	}
	if expr.kind == .infix {
		// `k in m` / `k !in m` -> `__map_exists(&m, &__k)` (negated for `!in`).
		op := expr.data.infix.operator.kind
		if op == .key_in || op == .not_in {
			infix := c.extract_in_operand(code_ast, stmts, expr_id, scope_id)
			mtype := c.map_type_of(code_ast, infix.data.infix.right) or { 0 }
			if mtype > 0 {
				move_stmts(stmts, c.make_map_exists_expr(code_ast, expr_id, infix, mtype))
				return stmts
			}
			// `x in a` / `x !in a` -> `__array_exists(&a, &__k, kind)` (negated for `!in`).
			// NOTE: literal/fixed arrays are desugared in `rewrite_in_array_exprs`...
			atype := c.dyn_array_type_of(code_ast, infix.data.infix.right) or { 0 }
			if atype > 0 {
				move_stmts(stmts, c.make_array_exists_expr(code_ast, expr_id, infix, atype))
				return stmts
			}
		}
		expr_ids := []ast.ExprId{@allocator: c.allocator}
		expr_ids << expr_id
		leaf_id := expr.data.infix.left
		for {
			leaf := code_ast.expr(leaf_id)
			if leaf.kind != .infix {
				break
			}
			inner_op := leaf.data.infix.operator.kind
			if inner_op == .key_in || inner_op == .not_in {
				break
			}
			expr_ids << leaf_id
			leaf_id = leaf.data.infix.left
		}
		move_stmts(stmts, c.extract_map_reads(code_ast, leaf_id, scope_id))
		for i := expr_ids.len - 1; i >= 0; i-- {
			node_id := expr_ids[i]
			node := code_ast.expr(node_id)
			node_op := node.data.infix.operator.kind
			if node_op == .and || node_op == .or {
				move_stmts(stmts, c.extract_logical_operand_map_reads(code_ast, node_id, node, scope_id))
			} else {
				move_stmts(stmts, c.extract_map_reads(code_ast, node.data.infix.right, scope_id))
			}
		}
		expr_ids.free()
		return stmts
	}
	if expr.kind == .prefix {
		move_stmts(stmts, c.extract_map_reads(code_ast, expr.data.prefix.right, scope_id))
		return stmts
	}
	if expr.kind == .cast_expr || expr.kind == .group {
		move_stmts(stmts, c.extract_map_reads(code_ast, expr.data.group.left, scope_id))
		return stmts
	}
	if expr.kind == .assign {
		move_stmts(stmts, c.extract_map_reads(code_ast, expr.data.infix.right, scope_id))
		return stmts
	}
	if expr.kind == .call {
		move_stmts(stmts, c.extract_map_reads(code_ast, expr.data.call.left, scope_id))
		for _, a in expr.data.call.exprs {
			move_stmts(stmts, c.extract_map_reads(code_ast, a, scope_id))
		}
		if expr.data.call.or_block != ast.c_nothing {
			c.rewrite_map_block(code_ast, expr.data.call.or_block)
		}
		return stmts
	}
	if expr.kind == .string_inter {
		for _, e in expr.data.sinter.exprs {
			move_stmts(stmts, c.extract_map_reads(code_ast, e, scope_id))
		}
		return stmts
	}
	if expr.kind == .member {
		move_stmts(stmts, c.extract_map_reads(code_ast, expr.data.ident.left, scope_id))
		return stmts
	}
	if expr.kind == .if_expr {
		move_stmts(stmts, c.extract_map_reads(code_ast, expr.data.if_.cond, scope_id))
		for _, ei in expr.data.if_.elseif {
			move_stmts(stmts, c.extract_map_reads(code_ast, ei.cond, scope_id))
		}
		c.rewrite_map_in_if_expr(code_ast, expr)
		return stmts
	}
	if expr.kind == .struct_init {
		for _, kv in expr.data.struct_ini.kvs {
			move_stmts(stmts, c.extract_map_reads(code_ast, kv.value, scope_id))
		}
		return stmts
	}
	return stmts
}

// rewrite_map_in_if_expr rewrites map syntax in the `if/else if/else` body of `expr`.
fn (c &Cat) rewrite_map_in_if_expr(code_ast &ast.Ast, expr ast.Expr) {
	c.rewrite_map_block(code_ast, expr.data.if_.body)
	for _, ei in expr.data.if_.elseif {
		c.rewrite_map_block(code_ast, ei.body)
	}
	c.rewrite_map_block(code_ast, expr.data.if_.else_id)
}

// expr_has_map_ops returns `true` if `expr_id` contains map desugared syntax.
fn (c &Cat) expr_has_map_ops(code_ast &ast.Ast, expr_id ast.ExprId) bool {
	if expr_id == ast.c_nothing {
		return false
	}
	expr := code_ast.expr(expr_id)
	if expr.kind == .map_init {
		return true
	}
	// NOTE: port: the probe gates `extract_map_reads`, which also rewrites `or { }` bodies and `if` branches
	if expr.kind == .if_expr {
		return true
	}
	if expr.kind == .call && expr.data.call.or_block != ast.c_nothing {
		return true
	}
	if expr.kind == .index {
		if expr.data.index.or_block != ast.c_nothing {
			return true
		}
		mtype := c.map_type_of(code_ast, expr.data.index.left) or { 0 }
		if mtype > 0 {
			return true
		}
		// a map typed base that is no ident (`f()[k]`) is stored to a temp (`normalize_map_index_base`)
		if scope_id := c.expr_scope_id(code_ast, expr.data.index.left) {
			base_type := c.infer.infer_type_from_expr(code_ast, scope_id, expr.data.index.left) or { 0 }
			if base_type > 0
				&& c.types_reg.kind_of(c.facts.resolve_type(base_type, scope_id, ptr: false, alias: true)) == .map_type {
				return true
			}
		}
		return c.expr_has_map_ops(code_ast, expr.data.index.left) || c.expr_has_map_ops(code_ast, expr.data.index.right)
	}
	if expr.kind == .infix {
		op := expr.data.infix.operator.kind
		if op == .key_in || op == .not_in {
			// the desugar decides between the map and the dynamic array form
			return true
		}
		cur := expr_id
		for {
			node := code_ast.expr(cur)
			if node.kind != .infix {
				break
			}
			node_op := node.data.infix.operator.kind
			if node_op == .key_in || node_op == .not_in {
				break
			}
			if c.expr_has_map_ops(code_ast, node.data.infix.right) {
				return true
			}
			cur = node.data.infix.left
		}
		return c.expr_has_map_ops(code_ast, cur)
	}
	if expr.kind == .prefix {
		return c.expr_has_map_ops(code_ast, expr.data.prefix.right)
	}
	if expr.kind == .cast_expr || expr.kind == .group {
		return c.expr_has_map_ops(code_ast, expr.data.group.left)
	}
	if expr.kind == .assign {
		return c.expr_has_map_ops(code_ast, expr.data.infix.right)
	}
	if expr.kind == .call {
		if c.expr_has_map_ops(code_ast, expr.data.call.left) {
			return true
		}
		for _, a in expr.data.call.exprs {
			if c.expr_has_map_ops(code_ast, a) {
				return true
			}
		}
		return false
	}
	if expr.kind == .struct_init {
		for _, kv in expr.data.struct_ini.kvs {
			if c.expr_has_map_ops(code_ast, kv.value) {
				return true
			}
		}
		return false
	}
	if expr.kind == .string_inter {
		for _, e in expr.data.sinter.exprs {
			if c.expr_has_map_ops(code_ast, e) {
				return true
			}
		}
		return false
	}
	if expr.kind == .member {
		return c.expr_has_map_ops(code_ast, expr.data.ident.left)
	}
	return false
}

fn (c &Cat) rewrite_map_block(code_ast &ast.Ast, block_id ast.StmtId) {
	if block_id == ast.c_nothing {
		return
	}
	block := code_ast.stmt(block_id)
	if block.kind != .block {
		return
	}
	nested := block.data.block.body
	rewritten := c.rewrite_map_stmts(code_ast, nested)
	code_ast.set_stmt(block_id, ast.Stmt{
		kind: .block
		pos:  block.pos
		data: ast.StmtData{
			block: ast.BlockData{
				is_scoped: block.data.block.is_scoped
				scope_id:  block.data.block.scope_id
				body:      rewritten
			}
		}
	})
}

// rewrite_for_cond_map_stmts rewrites map syntax in `while`/`for` loop conditions.
fn (c &Cat) rewrite_for_cond_map_stmts(code_ast &ast.Ast, for_id ast.StmtId, stmt ast.Stmt) []ast.StmtId {
	pos := stmt.pos
	out := []ast.StmtId{cap: 1, @allocator: c.allocator}
	body_stmt := code_ast.stmt(stmt.data.for_.stmt_body)
	if body_stmt.kind != .block {
		out << for_id
		return out
	}
	scope_id := body_stmt.data.block.scope_id

	guard := c.extract_map_reads(code_ast, stmt.data.for_.cond, scope_id)
	neg := ast_not(code_ast, stmt.data.for_.cond, pos)
	brk_body := []ast.StmtId{cap: 1, @allocator: c.allocator}
	brk_body << code_ast.make_stmt(ast.Stmt{
		kind: .break_stmt
		pos:  pos
		data: ast.StmtData{
			scoperef: ast.ScopeRefData{
				scope_id: scope_id
			}
		}
	})
	brk_block := code_ast.make_stmt(ast.Stmt{
		kind: .block
		pos:  pos
		data: ast.StmtData{
			block: ast.BlockData{
				is_scoped: false
				scope_id:  scope_id
				body:      brk_body
			}
		}
	})
	if_expr := code_ast.make_expr(ast.Expr{
		kind: .if_expr
		pos:  pos
		data: ast.ExprData{
			if_: ast.IfExprData{
				cond: neg
				body: brk_block
			}
		}
	})
	guard << ast_expr_stmt(code_ast, if_expr, pos)

	new_body := []ast.StmtId{cap: guard.len + body_stmt.data.block.body.len, @allocator: c.allocator}
	append_stmts(new_body, guard)
	append_stmts(new_body, body_stmt.data.block.body)
	code_ast.set_stmt(stmt.data.for_.stmt_body, ast.Stmt{
		kind: .block
		pos:  body_stmt.pos
		data: ast.StmtData{
			block: ast.BlockData{
				is_scoped: body_stmt.data.block.is_scoped
				scope_id:  scope_id
				body:      new_body
			}
		}
	})
	guard.free()

	true_lit := ast_literal(code_ast, .bool, 'true', pos)
	code_ast.set_stmt(for_id, ast.Stmt{
		kind: .for_stmt
		pos:  pos
		data: ast.StmtData{
			for_: ast.ForData{
				init:      stmt.data.for_.init
				cond:      true_lit
				incr:      stmt.data.for_.incr
				stmt_body: stmt.data.for_.stmt_body
				style:     stmt.data.for_.style
				ident:     stmt.data.for_.ident
				key_ident: stmt.data.for_.key_ident
				prelude:   stmt.data.for_.prelude
			}
		}
	})
	out << for_id
	return out
}

// extract_logical_operand_map_reads extracts the map reads of `b` of `a && b` / `a || b` (`expr_id`).
// `b` only runs if `a` does not decide the result, so the reads `b` needs run in an `if` and do not
// share temps with the statement.
// NOTE: a fn of its own, `extract_map_reads` recurses once per term of a long `a || b || ...` chain
fn (c &Cat) extract_logical_operand_map_reads(code_ast &ast.Ast, expr_id ast.ExprId, expr ast.Expr, scope_id string) []ast.StmtId {
	outer_read_temps := c.rewrite_state.map_read_temps.clone(c.allocator)
	right_stmts := c.extract_map_reads(code_ast, expr.data.infix.right, scope_id)
	c.rewrite_state.map_read_temps.free()
	c.rewrite_state.map_read_temps = outer_read_temps
	if right_stmts.len == 0 {
		return right_stmts
	}
	return c.make_logical_operand_stmts(code_ast, expr_id, expr, right_stmts, scope_id)
}

// make_logical_operand_stmts desugars `a && b` / `a || b` (`expr_id`) whose `b` needs the statements
// `right_stmts` first into `__mlog := a; if __mlog { <right_stmts>; __mlog = b }` (`if !__mlog`
// for `||`) and returns the statements, the expression becomes `__mlog`. It frees `right_stmts`.
fn (c &Cat) make_logical_operand_stmts(code_ast &ast.Ast, expr_id ast.ExprId, expr ast.Expr, right_stmts []ast.StmtId, scope_id string) []int {
	pos := expr.pos
	tmp := c.facts.intern('__mlog_${c.rewrite_state.desugar_counter}'@(c.allocator))
	c.rewrite_state.desugar_counter++
	bool_tid := c.types_reg.add_primitive(.bool)
	stmts := []ast.StmtId{cap: 2, @allocator: c.allocator}
	stmts << ast_decl_typed(code_ast, tmp, expr.data.infix.left, bool_tid, scope_id, pos)
	c.upsert_var(scope_id, tmp, bool_tid) or { c.error_type(code_ast, err.msg(), pos: pos) }
	body := right_stmts.clone(c.allocator)
	right_stmts.free()
	body << ast_expr_stmt(code_ast, ast_assign(code_ast, ast_ident(code_ast, tmp, scope_id, pos), expr.data.infix.right, pos), pos)
	block := code_ast.make_stmt(ast.Stmt{
		kind: .block
		pos:  pos
		data: ast.StmtData{
			block: ast.BlockData{
				is_scoped: false
				scope_id:  scope_id
				body:      body
			}
		}
	})
	cond := if expr.data.infix.operator.kind == .and {
		ast_ident(code_ast, tmp, scope_id, pos)
	} else {
		ast_not(code_ast, ast_ident(code_ast, tmp, scope_id, pos), pos)
	}
	stmts << ast_expr_stmt(code_ast, code_ast.make_expr(ast.Expr{
		kind: .if_expr
		pos:  pos
		data: ast.ExprData{
			if_: ast.IfExprData{
				cond: cond
				body: block
			}
		}
	}), pos)
	code_ast.set_expr(expr_id, ast.Expr{
		kind: .ident
		pos:  pos
		data: ast.ExprData{
			ident: ast.IdentData{
				value:    tmp
				scope_id: scope_id
			}
		}
	})
	return stmts
}

// map_read_temps_key returns the statement key for `m[k]` read `idx` (intended for c.rewrite_state.map_read_temps).
// NOTE: '' = not shareable (the host returns `none`).
fn (c &Cat) map_read_temps_key(code_ast &ast.Ast, target ast.Expr, idx ast.Expr) string {
	if idx.data.index.or_block != ast.c_nothing {
		return ''
	}
	index := code_ast.expr(idx.data.index.right)
	if index.kind == .basic_lit {
		return c.facts.intern('${target.data.ident.scope_id}.${target.data.ident.value}[${index.data.lit.lit_kind}:${index.data.lit.value}]'@(c.allocator))
	}
	if index.kind == .ident {
		return c.facts.intern('${target.data.ident.scope_id}.${target.data.ident.value}[id:${index.data.ident.value}]'@(c.allocator))
	}
	return ''
}

// map_type_of returns the map TypeId of the variable referenced by `left_id`, or `none`.
fn (c &Cat) map_type_of(code_ast &ast.Ast, left_id ast.ExprId) ?types.TypeId {
	if left_id == ast.c_nothing {
		return none
	}
	left := code_ast.expr(left_id)
	if left.kind == .ident {
		tid := c.facts.find_var(left.data.ident.value, left.data.ident.scope_id)
		if tid <= 0 {
			return none
		}
		resolved := c.facts.resolve_type(tid, left.data.ident.scope_id, ptr: false, alias: true)
		if c.types_reg.kind_of(resolved) != .map_type {
			return none
		}
		return resolved
	}
	// map at the end of a member/index (e.g. `p.prefix_lu[k]`, `k in obj.m`)
	if left.kind == .member || left.kind == .index {
		scope_id := c.expr_scope_id(code_ast, left_id) or { return none }
		t_raw := c.infer.infer_type_from_expr(code_ast, scope_id, left_id) or { return none }
		resolved := c.facts.resolve_type(t_raw, scope_id, ptr: false, alias: true)
		if c.types_reg.kind_of(resolved) != .map_type {
			return none
		}
		return resolved
	}
	return none
}

fn (c &Cat) normalize_map_index_base(code_ast &ast.Ast, stmts []ast.StmtId, expr_id ast.ExprId, scope_id string) ast.Expr {
	idx := code_ast.expr(expr_id)
	base := code_ast.expr(idx.data.index.left)
	if base.kind == .ident {
		return idx
	}
	base_type := c.infer.infer_type_from_expr(code_ast, scope_id, idx.data.index.left) or {
		return idx
	}
	rt := c.facts.resolve_type(base_type, scope_id, ptr: false, alias: true)
	rec := c.types_reg.get(rt)
	if rec.kind != .map_type {
		return idx
	}
	tmp := c.facts.intern('__mbase_${c.rewrite_state.desugar_counter}'@(c.allocator))
	c.rewrite_state.desugar_counter++
	key_c := c.infer.map_concrete(rec.data.mp.key_type, scope_id)
	val_c := c.infer.map_concrete(rec.data.mp.value_type, scope_id)
	base_tid := c.types_reg.add_map(key_c, val_c)
	stmts << ast_decl_typed(code_ast, tmp, idx.data.index.left, base_tid, scope_id, idx.pos)
	if base.kind == .member || base.kind == .index {
		c.rewrite_state.map_base_sources[c.facts.intern('${scope_id}.${tmp}'@(c.allocator))] = idx.data.index.left
	}
	c.upsert_var(scope_id, tmp, base_tid) or {
		c.error_type(code_ast, err.msg(), pos: idx.pos)
	}
	new_idx := ast.Expr{
		kind: .index
		pos:  idx.pos
		data: ast.ExprData{
			index: ast.IndexData{
				left:     ast_ident(code_ast, tmp, scope_id, idx.pos)
				right:    idx.data.index.right
				or_block: idx.data.index.or_block
			}
		}
	}
	code_ast.set_expr(expr_id, new_idx)
	return new_idx
}

// extract_in_operand extracts right side of map literal/member/index `x in <right>` / `x !in <right>` into a temp local.
fn (c &Cat) extract_in_operand(code_ast &ast.Ast, stmts []ast.StmtId, expr_id ast.ExprId, scope_id string) ast.Expr {
	infix := code_ast.expr(expr_id)
	right := code_ast.expr(infix.data.infix.right)
	if right.kind == .map_init {
		move_stmts(stmts, c.extract_map_reads(code_ast, infix.data.infix.right, scope_id))
		return infix
	}
	if right.kind != .member && right.kind != .index {
		return infix
	}
	t := c.infer.infer_type_from_expr(code_ast, scope_id, infix.data.infix.right) or {
		return infix
	}
	rt := c.infer.map_concrete(t, scope_id)
	rec := c.types_reg.get(rt)
	if rec.refs > 0 {
		return infix
	}
	if rec.kind != .map_type && rec.kind != .array {
		return infix
	}
	move_stmts(stmts, c.extract_map_reads(code_ast, infix.data.infix.right, scope_id))
	tmp := c.facts.intern('__in_rhs_${c.rewrite_state.desugar_counter}'@(c.allocator))
	c.rewrite_state.desugar_counter++
	stmts << ast_decl_typed(code_ast, tmp, infix.data.infix.right, rt, scope_id, infix.pos)
	c.upsert_var(scope_id, tmp, rt) or { c.error_type(code_ast, err.msg(), pos: infix.pos) }
	new_infix := ast.Expr{
		kind: .infix
		pos:  infix.pos
		data: ast.ExprData{
			infix: ast.InfixData{
				left:     infix.data.infix.left
				right:    ast_ident(code_ast, tmp, scope_id, infix.pos)
				operator: infix.data.infix.operator
			}
		}
	}
	code_ast.set_expr(expr_id, new_infix)
	return new_infix
}

// make_map_init_stmts desugars a `MapInitExpr` decl into a `__new_map` call + `.set` calls.
fn (c &Cat) make_map_init_stmts(code_ast &ast.Ast, map_ident string, scope_id string, pos w.Pos, expr ast.Expr) []ast.StmtId {
	c.facts.stats.desugar.map_init_expr--
	key_type := expr.data.map_ini.key_tid
	value_type := expr.data.map_ini.value_tid
	if expr.data.map_ini.kvs.len > 0 && (key_type <= 0 || c.types_reg.is_unknown(key_type)) {
		kv := expr.data.map_ini.kvs[0]
		kt := c.infer.infer_type_from_expr(code_ast, scope_id, kv.key) or { 0 }
		if kt > 0 {
			key_type = kt
		}
		vt := c.infer.infer_type_from_expr(code_ast, scope_id, kv.value) or { 0 }
		if vt > 0 {
			value_type = vt
		}
	}
	key_c := c.infer.map_concrete(key_type, scope_id)
	val_c := c.infer.map_concrete(value_type, scope_id)
	stmts := []ast.StmtId{cap: 1 + expr.data.map_ini.kvs.len * 3, @allocator: c.allocator}
	if !c.check_map_kv_types(code_ast, key_c, val_c, pos) {
		return stmts
	}
	key_store := c.map_key_store_type(key_c, scope_id)
	kb := c.map_field_bytes(key_store)
	vb := c.map_field_bytes(val_c)
	kk := c.map_key_kind(key_store)

	new_args := []ast.ExprId{cap: 4, @allocator: c.allocator}
	new_args << c.make_type_size_expr(code_ast, key_store, kb, pos)
	new_args << c.make_type_size_expr(code_ast, val_c, vb, pos)
	new_args << ast_literal(code_ast, .integer, code_ast.own('${kk}'@(c.allocator)), pos)
	new_fn := if expr.data.map_ini.alloc_id != ast.c_nothing {
		new_args << expr.data.map_ini.alloc_id
		w.c_builtin_map_new_alloc_fn
	} else {
		w.c_builtin_map_new_fn
	}
	call := ast_fn_call(code_ast, new_fn, new_args, scope_id, pos)
	map_tid := c.types_reg.add_map(key_c, val_c)
	stmts << ast_decl_typed(code_ast, map_ident, call, map_tid, scope_id, pos)
	c.upsert_var(scope_id, map_ident, map_tid) or {
		c.error_type(code_ast, err.msg(), pos: pos)
	}

	for _, kv in expr.data.map_ini.kvs {
		move_stmts(stmts, c.make_map_set_pair(code_ast, map_ident, kv.key, kv.value, key_c, val_c, scope_id, pos))
	}
	return stmts
}

// make_map_set_stmts desugars `m[k] = v` into temp decls + `__map_mset(&k, &v)`.
fn (c &Cat) make_map_set_stmts(code_ast &ast.Ast, idx ast.Expr, value_expr ast.ExprId, mtype types.TypeId) []ast.StmtId {
	target := code_ast.expr(idx.data.index.left)
	if target.kind != .ident {
		return []int{@allocator: c.allocator}
	}
	scope_id := target.data.ident.scope_id
	mrec := c.types_reg.get(mtype)
	key_c := c.infer.map_concrete(mrec.data.mp.key_type, scope_id)
	val_c := c.infer.map_concrete(mrec.data.mp.value_type, scope_id)
	if !c.check_map_kv_types(code_ast, key_c, val_c, idx.pos) {
		return []int{@allocator: c.allocator}
	}
	return c.make_map_set_pair(code_ast, target.data.ident.value, idx.data.index.right, value_expr, key_c, val_c, scope_id, idx.pos)
}

// make_map_set_pair generates `__k := key; __v := value; __map_mset(&__k, &__v)`.
fn (c &Cat) make_map_set_pair(code_ast &ast.Ast, map_ident string, key_expr ast.ExprId, value_expr ast.ExprId, key_type types.TypeId, value_type types.TypeId, scope_id string, pos w.Pos) []ast.StmtId {
	stmts := []ast.StmtId{cap: 3, @allocator: c.allocator}

	move_stmts(stmts, c.extract_map_reads(code_ast, key_expr, scope_id))
	key_store := c.map_key_store(code_ast, key_expr, key_type, scope_id, pos)
	k_ident := c.facts.intern('__mset_k_${c.rewrite_state.desugar_counter}'@(c.allocator))
	c.rewrite_state.desugar_counter++
	stmts << ast_decl_typed(code_ast, k_ident, key_store.expr, key_store.tid, scope_id, pos)
	c.upsert_var(scope_id, k_ident, key_store.tid) or { c.error_type(code_ast, err.msg(), pos: pos) }

	move_stmts(stmts, c.extract_map_reads(code_ast, value_expr, scope_id))
	v_ident := c.facts.intern('__mset_v_${c.rewrite_state.desugar_counter}'@(c.allocator))
	c.rewrite_state.desugar_counter++
	stmts << ast_decl_typed(code_ast, v_ident, value_expr, value_type, scope_id, pos)
	c.upsert_var(scope_id, v_ident, value_type) or { c.error_type(code_ast, err.msg(), pos: pos) }

	addr_m := ast_addr_of(code_ast, ast_ident(code_ast, map_ident, scope_id, pos), pos)
	addr_k := ast_addr_of(code_ast, ast_ident(code_ast, k_ident, scope_id, pos), pos)
	addr_v := ast_addr_of(code_ast, ast_ident(code_ast, v_ident, scope_id, pos), pos)
	set_args := []ast.ExprId{cap: 3, @allocator: c.allocator}
	set_args << addr_m
	set_args << addr_k
	set_args << addr_v
	call := ast_fn_call(code_ast, w.c_builtin_map_set_fn, set_args, scope_id, pos)
	stmts << ast_expr_stmt(code_ast, call, pos)
	return stmts
}

// store_modified_copies_of_map_reads returns the statements storing the modified copies of all map reads of
// `m[k1]...[kn] = v`.
fn (c &Cat) store_modified_copies_of_map_reads(code_ast &ast.Ast, inner ast.Expr, pos w.Pos) []ast.StmtId {
	stmts := []ast.StmtId{@allocator: c.allocator}
	val_ident := inner.data.ident.value
	val_scope_id := inner.data.ident.scope_id
	for {
		key := c.facts.intern('${val_scope_id}.${val_ident}'@(c.allocator))
		if !(key in c.rewrite_state.map_elem_temps) {
			break
		}
		elem := c.rewrite_state.map_elem_temps[key]
		stmts << c.store_modified_copy_of_map_elem(code_ast, elem, val_ident, pos)
		val_ident = elem.map_ident
		val_scope_id = elem.scope_id
	}
	move_stmts(stmts, c.store_modified_copy_of_map_base(code_ast, val_ident, val_scope_id, pos))

	base_key := '${val_scope_id}.${val_ident}'@(c.allocator)
	if base_key in c.rewrite_state.map_base_sources {
		c.store_modified_copy_of_member_root(code_ast, stmts, c.rewrite_state.map_base_sources[base_key], pos)
	}
	c.allocator.free(base_key.str)
	return stmts
}

fn (c &Cat) store_modified_copy_of_member_root(code_ast &ast.Ast, stmts []ast.StmtId, expr_id ast.ExprId, pos w.Pos) {
	root := map_member_root(code_ast, expr_id) or { return }
	key := c.facts.intern('${root.data.ident.scope_id}.${root.data.ident.value}'@(c.allocator))
	if key in c.rewrite_state.map_elem_temps {
		move_stmts(stmts, c.store_modified_copies_of_map_reads(code_ast, root, pos))
	}
}

// map_member_root returns the variable of `x` or `x.f1...fn` (`expr_id`), or `none`.
fn map_member_root(code_ast &ast.Ast, expr_id ast.ExprId) ?ast.Expr {
	expr := code_ast.expr(expr_id)
	if expr.kind == .ident {
		return expr
	}
	if expr.kind == .member {
		return map_member_root(code_ast, expr.data.ident.left)
	}
	return none
}

// store_modified_copy_of_map_base returns `x.f = ident` if `ident` is a copy of the map `x.f` (`__mbase`).
fn (c &Cat) store_modified_copy_of_map_base(code_ast &ast.Ast, ident string, scope_id string, pos w.Pos) []ast.StmtId {
	stmts := []ast.StmtId{@allocator: c.allocator}
	base_key := '${scope_id}.${ident}'@(c.allocator)
	defer {
		c.allocator.free(base_key.str)
	}
	if !(base_key in c.rewrite_state.map_base_sources) {
		return stmts
	}
	wb_left := code_ast.copy_expr_from(code_ast, c.rewrite_state.map_base_sources[base_key])
	wb_rhs := ast_ident(code_ast, ident, scope_id, pos)
	wb_id := ast_assign(code_ast, wb_left, wb_rhs, pos)
	if c.desugar_array_index_assign(code_ast, stmts, code_ast.expr(wb_id)) {
		return stmts
	}
	stmts << ast_expr_stmt(code_ast, wb_id, pos)
	return stmts
}

// store_modified_copy_of_map_elem returns `__map_set(&m, &k, &val_ident)` storing the map element copy `val_ident`.
fn (c &Cat) store_modified_copy_of_map_elem(code_ast &ast.Ast, t MapElemTemp, val_ident string, pos w.Pos) ast.StmtId {
	addr_m := ast_addr_of(code_ast, ast_ident(code_ast, t.map_ident, t.scope_id, pos), pos)
	addr_k := ast_addr_of(code_ast, ast_ident(code_ast, t.key_ident, t.scope_id, pos), pos)
	addr_v := ast_addr_of(code_ast, ast_ident(code_ast, val_ident, t.scope_id, pos), pos)
	args := []ast.ExprId{cap: 3, @allocator: c.allocator}
	args << addr_m
	args << addr_k
	args << addr_v
	call := ast_fn_call(code_ast, w.c_builtin_map_set_fn, args, t.scope_id, pos)
	return ast_expr_stmt(code_ast, call, pos)
}

// make_map_get_stmts desugars `x := m[k]` into:
//   `__k := k; __z := V{}; __r := __map_mget(&__k, &__z); x := *(&V(__r))`
fn (c &Cat) make_map_get_stmts(code_ast &ast.Ast, x_ident string, idx ast.Expr, mtype types.TypeId) []ast.StmtId {
	target := code_ast.expr(idx.data.index.left)
	if target.kind != .ident {
		return []int{@allocator: c.allocator}
	}
	map_ident := target.data.ident.value
	scope_id := target.data.ident.scope_id
	pos := idx.pos
	mrec := c.types_reg.get(mtype)
	key_c := c.infer.map_concrete(mrec.data.mp.key_type, scope_id)
	val_c := c.infer.map_concrete(mrec.data.mp.value_type, scope_id)
	stmts := []ast.StmtId{cap: 4, @allocator: c.allocator}
	if !c.check_map_kv_types(code_ast, key_c, val_c, pos) {
		return stmts
	}

	key_store := c.map_key_store(code_ast, idx.data.index.right, key_c, scope_id, pos)
	k_ident := c.facts.intern('__mget_k_${c.rewrite_state.desugar_counter}'@(c.allocator))
	c.rewrite_state.desugar_counter++
	stmts << ast_decl_typed(code_ast, k_ident, key_store.expr, key_store.tid, scope_id, pos)
	c.upsert_var(scope_id, k_ident, key_store.tid) or { c.error_type(code_ast, err.msg(), pos: pos) }

	z_ident := c.facts.intern('__mget_z_${c.rewrite_state.desugar_counter}'@(c.allocator))
	c.rewrite_state.desugar_counter++
	zexpr := c.make_type_default_expr(code_ast, val_c, scope_id)
	if c.has_init_without_allocator(code_ast, zexpr) {
		alloc_args := []ast.ExprId{cap: 1, @allocator: c.allocator}
		alloc_args << ast_addr_of(code_ast, ast_ident(code_ast, map_ident, scope_id, pos), pos)
		alloc_call := ast_fn_call(code_ast, w.c_builtin_map_allocator_fn, alloc_args, scope_id, pos)
		c.rewrite_init_allocators_in_expr(code_ast, zexpr, alloc_call)
	}
	c.extract_array_inits_from_expr(code_ast, stmts, zexpr, scope_id, bytecode.sizeof_value())
	move_stmts(stmts, c.extract_map_reads(code_ast, zexpr, scope_id))
	stmts << ast_decl_typed(code_ast, z_ident, zexpr, val_c, scope_id, pos)
	c.upsert_var(scope_id, z_ident, val_c) or { c.error_type(code_ast, err.msg(), pos: pos) }

	r_ident := c.facts.intern('__mget_r_${c.rewrite_state.desugar_counter}'@(c.allocator))
	c.rewrite_state.desugar_counter++
	get_args := []ast.ExprId{cap: 3, @allocator: c.allocator}
	get_args << ast_addr_of(code_ast, ast_ident(code_ast, map_ident, scope_id, pos), pos)
	get_args << ast_addr_of(code_ast, ast_ident(code_ast, k_ident, scope_id, pos), pos)
	get_args << ast_addr_of(code_ast, ast_ident(code_ast, z_ident, scope_id, pos), pos)
	get_call := ast_fn_call(code_ast, w.c_builtin_map_get_fn, get_args, scope_id, pos)
	stmts << ast_decl_typed(code_ast, r_ident, get_call, c.void_ref_tid(), scope_id, pos)
	c.upsert_var(scope_id, r_ident, c.void_ref_tid()) or { c.error_type(code_ast, err.msg(), pos: pos) }

	casted := ast_cast(code_ast, c.types_reg.ref_up(val_c), ast_ident(code_ast, r_ident, scope_id, pos), pos)
	deref := ast_value_deref(code_ast, casted, pos)
	value_id := deref
	if idx.data.index.or_block != ast.c_nothing {
		// `m[k] or { ... }` -> `x := if __map_exists(&m, &__k) { <get> } else { ... }`
		c.facts.stats.desugar.index_or_expr--
		exists_args := []ast.ExprId{cap: 2, @allocator: c.allocator}
		exists_args << ast_addr_of(code_ast, ast_ident(code_ast, map_ident, scope_id, pos), pos)
		exists_args << ast_addr_of(code_ast, ast_ident(code_ast, k_ident, scope_id, pos), pos)
		exists_call := ast_fn_call(code_ast, w.c_builtin_map_exists_fn, exists_args, scope_id, pos)
		body_stmts := []ast.StmtId{cap: 1, @allocator: c.allocator}
		body_stmts << ast_expr_stmt(code_ast, deref, pos)
		body := code_ast.make_stmt(ast.Stmt{
			kind: .block
			pos:  pos
			data: ast.StmtData{
				block: ast.BlockData{
					is_scoped: false
					scope_id:  scope_id
					body:      body_stmts
				}
			}
		})
		value_id = code_ast.make_expr(ast.Expr{
			kind: .if_expr
			pos:  pos
			data: ast.ExprData{
				if_: ast.IfExprData{
					is_expr: true
					cond:    exists_call
					body:    body
					else_id: idx.data.index.or_block
				}
			}
		})
	}
	stmts << ast_decl_typed(code_ast, x_ident, value_id, val_c, scope_id, pos)
	c.upsert_var(scope_id, x_ident, val_c) or { c.error_type(code_ast, err.msg(), pos: pos) }
	if idx.data.index.or_block == ast.c_nothing {
		elem_key := c.facts.intern('${scope_id}.${x_ident}'@(c.allocator))
		c.rewrite_state.map_elem_temps[elem_key] = MapElemTemp{
			map_ident: map_ident
			key_ident: k_ident
			scope_id:  scope_id
		}
	}
	return stmts
}

// void_ref_tid returns the `&void` TypeId the `__map_get` result is declared with.
fn (c &Cat) void_ref_tid() types.TypeId {
	return c.types_reg.add(types.TypeRec{
		kind: .void_type
		refs: 1
	})
}

// make_map_delete_stmts desugars `m.delete(k)` into `__k := k; __map_delete(&m, &__k)`.
fn (c &Cat) make_map_delete_stmts(code_ast &ast.Ast, call ast.Expr, callee ast.Expr, mtype types.TypeId) []ast.StmtId {
	stmts := []ast.StmtId{cap: 4, @allocator: c.allocator}
	if code_ast.expr(callee.data.ident.left).kind == .member {
		move_stmts(stmts, c.extract_map_reads(code_ast, callee.data.ident.left, code_ast.scope_id))
	}
	target := code_ast.expr(callee.data.ident.left)
	if target.kind != .ident && target.kind != .member {
		c.error_type(code_ast, '`${w.c_map_method_delete}()` needs a map variable or field, assign the map to a variable first'@error,
			pos: call.pos
		)
		return stmts
	}
	if call.data.call.exprs.len == 0 {
		return stmts
	}
	scope_id := target.data.ident.scope_id
	pos := call.pos
	mrec := c.types_reg.get(mtype)
	key_c := c.infer.map_concrete(mrec.data.mp.key_type, scope_id)

	key_expr := call.data.call.exprs[call.data.call.exprs.len - 1]
	move_stmts(stmts, c.extract_map_reads(code_ast, key_expr, scope_id))
	key_store := c.map_key_store(code_ast, key_expr, key_c, scope_id, pos)
	k_ident := c.facts.intern('__mdel_k_${c.rewrite_state.desugar_counter}'@(c.allocator))
	c.rewrite_state.desugar_counter++
	stmts << ast_decl_typed(code_ast, k_ident, key_store.expr, key_store.tid, scope_id, pos)
	c.upsert_var(scope_id, k_ident, key_store.tid) or { c.error_type(code_ast, err.msg(), pos: pos) }

	del_args := []ast.ExprId{cap: 2, @allocator: c.allocator}
	del_args << ast_addr_of(code_ast, callee.data.ident.left, pos)
	del_args << ast_addr_of(code_ast, ast_ident(code_ast, k_ident, scope_id, pos), pos)
	del_call := ast_fn_call(code_ast, w.c_builtin_map_delete_fn, del_args, scope_id, pos)
	stmts << ast_expr_stmt(code_ast, del_call, pos)

	c.store_modified_copy_of_member_root(code_ast, stmts, callee.data.ident.left, pos)
	return stmts
}

// make_map_free_stmts desugars `m.free()` into `__map_free(&m)`.
fn (c &Cat) make_map_free_stmts(code_ast &ast.Ast, callee ast.Expr, pos w.Pos) []ast.StmtId {
	stmts := []ast.StmtId{cap: 1, @allocator: c.allocator}
	target := code_ast.expr(callee.data.ident.left)
	if target.kind != .ident && target.kind != .member {
		return stmts
	}
	scope_id := target.data.ident.scope_id
	addr_m := ast_addr_of(code_ast, callee.data.ident.left, pos)
	args := []ast.ExprId{cap: 1, @allocator: c.allocator}
	args << addr_m
	call := ast_fn_call(code_ast, w.c_builtin_map_free_fn, args, scope_id, pos)
	stmts << ast_expr_stmt(code_ast, call, pos)
	return stmts
}

// make_map_exists_expr desugars a `k in m` / `k !in m` infix (at `expr_id`)
fn (c &Cat) make_map_exists_expr(code_ast &ast.Ast, expr_id ast.ExprId, infix ast.Expr, mtype types.TypeId) []ast.StmtId {
	stmts := []ast.StmtId{@allocator: c.allocator}
	map_target := code_ast.expr(infix.data.infix.right)
	if map_target.kind != .ident {
		return stmts
	}
	map_ident := map_target.data.ident.value
	map_scope := map_target.data.ident.scope_id
	pos := infix.pos
	mrec := c.types_reg.get(mtype)
	key_c := c.infer.map_concrete(mrec.data.mp.key_type, map_scope)

	move_stmts(stmts, c.extract_map_reads(code_ast, infix.data.infix.left, map_scope))
	key_store := c.map_key_store(code_ast, infix.data.infix.left, key_c, map_scope, pos)
	k_ident := c.facts.intern('__mhas_k_${c.rewrite_state.desugar_counter}'@(c.allocator))
	c.rewrite_state.desugar_counter++
	stmts << ast_decl_typed(code_ast, k_ident, key_store.expr, key_store.tid, map_scope, pos)
	c.upsert_var(map_scope, k_ident, key_store.tid) or { c.error_type(code_ast, err.msg(), pos: pos) }

	args := []ast.ExprId{cap: 2, @allocator: c.allocator}
	args << ast_addr_of(code_ast, ast_ident(code_ast, map_ident, map_scope, pos), pos)
	args << ast_addr_of(code_ast, ast_ident(code_ast, k_ident, map_scope, pos), pos)
	call := ast_fn_call(code_ast, w.c_builtin_map_exists_fn, args, map_scope, pos)
	final := if infix.data.infix.operator.kind == .not_in {
		ast_not(code_ast, call, pos)
	} else {
		call
	}
	c.facts.stats.desugar.in_expr--
	code_ast.set_expr(expr_id, code_ast.expr(final))
	return stmts
}

fn (c &Cat) for_in_map_type(code_ast &ast.Ast, stmt ast.Stmt) ?types.TypeId {
	if stmt.data.for_.style != .for_in_array || stmt.data.for_.cond == ast.c_nothing {
		return none
	}
	if mtype := c.map_type_of(code_ast, stmt.data.for_.cond) {
		return mtype
	}
	body_stmt := code_ast.stmt(stmt.data.for_.stmt_body)
	scope_id := if body_stmt.kind == .block {
		body_stmt.data.block.scope_id
	} else {
		code_ast.scope_id
	}
	t := c.infer.infer_type_from_expr(code_ast, scope_id, stmt.data.for_.cond) or { return none }
	resolved := c.facts.resolve_type(t, scope_id, ptr: false, alias: true)
	if c.types_reg.kind_of(resolved) != .map_type {
		return none
	}
	return resolved
}

// make_for_in_map_stmts desugars `for key, val in <map> { body }`.
fn (c &Cat) make_for_in_map_stmts(code_ast &ast.Ast, stmt ast.Stmt, mtype types.TypeId) []ast.StmtId {
	pos := stmt.pos
	scope_id := code_ast.scope_id
	stmts := []ast.StmtId{cap: 3, @allocator: c.allocator}

	if stmt.data.for_.key_ident == '' {
		c.error_type(code_ast, '(${@code.file}:${@code.line}) map iteration requires both a key and a value variable: `for k, v in m {}`. Use `_` for unused ones'@error,
			pos: pos
		)
		return stmts
	}
	if !c.check_for_in_map_idents(code_ast, stmt, pos) {
		return stmts
	}
	mrec := c.types_reg.get(mtype)
	key_c := c.infer.map_concrete(mrec.data.mp.key_type, scope_id)
	val_c := c.infer.map_concrete(mrec.data.mp.value_type, scope_id)

	// Handle `for k, v in #{...}`
	move_stmts(stmts, c.extract_map_reads(code_ast, stmt.data.for_.cond, scope_id))

	// __for_map_N := <iterable>
	map_tmp := c.facts.intern('${c_tmp_for_map_prefix}${c.rewrite_state.desugar_counter}'@(c.allocator))
	c.rewrite_state.desugar_counter++
	map_tid := c.types_reg.add_map(key_c, val_c)
	stmts << ast_decl_typed(code_ast, map_tmp, stmt.data.for_.cond, map_tid, scope_id, pos)
	c.upsert_var(scope_id, map_tmp, map_tid) or {
		c.error_type(code_ast, err.msg(), pos: pos)
	}

	// __for_mlen_N := __map_kv_len(&__for_map_N)
	mlen_tmp := c.facts.intern('${c_tmp_for_mlen_prefix}${c.rewrite_state.desugar_counter}'@(c.allocator))
	c.rewrite_state.desugar_counter++
	len_args := []ast.ExprId{cap: 1, @allocator: c.allocator}
	len_args << ast_addr_of(code_ast, ast_ident(code_ast, map_tmp, scope_id, pos), pos)
	len_call := ast_fn_call(code_ast, w.c_builtin_map_kv_len_fn, len_args, scope_id, pos)
	stmts << ast_decl_typed(code_ast, mlen_tmp, len_call, c.types_reg.add_primitive(.int), scope_id, pos)
	c.upsert_var(scope_id, mlen_tmp, c.types_reg.add_primitive(.int)) or {
		c.error_type(code_ast, err.msg(), pos: pos)
	}

	idx_ident := c.facts.intern('${c_tmp_for_midx_prefix}${c.rewrite_state.desugar_counter}'@(c.allocator))
	c.rewrite_state.desugar_counter++
	body_stmt := code_ast.stmt(stmt.data.for_.stmt_body)
	original_body := []ast.StmtId{@allocator: c.allocator}
	body_scope_id := scope_id
	body_scoped := false
	if body_stmt.kind == .block {
		append_stmts(original_body, body_stmt.data.block.body)
		body_scope_id = body_stmt.data.block.scope_id
		body_scoped = body_stmt.data.block.is_scoped
	} else {
		original_body << stmt.data.for_.stmt_body
	}

	new_body_stmts := []ast.StmtId{cap: original_body.len + 5, @allocator: c.allocator}

	// if !__map_kv_has_index(&__for_map_N, __for_midx_N) { continue }
	has_args := []ast.ExprId{cap: 2, @allocator: c.allocator}
	has_args << ast_addr_of(code_ast, ast_ident(code_ast, map_tmp, body_scope_id, pos), pos)
	has_args << ast_ident(code_ast, idx_ident, body_scope_id, pos)
	has_call := ast_fn_call(code_ast, w.c_builtin_map_kv_has_index_fn, has_args, body_scope_id, pos)
	cont_body := []ast.StmtId{cap: 1, @allocator: c.allocator}
	cont_body << code_ast.make_stmt(ast.Stmt{
		kind: .continue_stmt
		pos:  pos
		data: ast.StmtData{
			scoperef: ast.ScopeRefData{
				scope_id: body_scope_id
			}
		}
	})
	cont_block := code_ast.make_stmt(ast.Stmt{
		kind: .block
		pos:  pos
		data: ast.StmtData{
			block: ast.BlockData{
				is_scoped: false
				scope_id:  body_scope_id
				body:      cont_body
			}
		}
	})
	guard := code_ast.make_expr(ast.Expr{
		kind: .if_expr
		pos:  pos
		data: ast.ExprData{
			if_: ast.IfExprData{
				cond: ast_not(code_ast, has_call, pos)
				body: cont_block
			}
		}
	})
	new_body_stmts << ast_expr_stmt(code_ast, guard, pos)

	if stmt.data.for_.key_ident != w.c_ignore_ident {
		key_store := c.map_key_store_type(key_c, body_scope_id)
		move_stmts(new_body_stmts, c.make_map_kv_bind_stmts(code_ast, stmt.data.for_.key_ident, w.c_builtin_map_kv_key_fn, c_tmp_for_mkey_ptr_prefix, map_tmp, idx_ident, key_c, key_store, body_scope_id, pos))
	}
	if stmt.data.for_.ident != w.c_ignore_ident {
		move_stmts(new_body_stmts, c.make_map_kv_bind_stmts(code_ast, stmt.data.for_.ident, w.c_builtin_map_kv_value_fn, c_tmp_for_mval_ptr_prefix, map_tmp, idx_ident, val_c, val_c, body_scope_id, pos))
	}
	append_stmts(new_body_stmts, original_body)
	original_body.free()

	new_block := code_ast.make_stmt(ast.Stmt{
		kind: .block
		pos:  pos
		data: ast.StmtData{
			block: ast.BlockData{
				is_scoped: body_scoped
				scope_id:  body_scope_id
				body:      new_body_stmts
			}
		}
	})
	zero := ast_literal(code_ast, .integer, '0', pos)
	stmts << code_ast.make_stmt(ast.Stmt{
		kind: .for_stmt
		pos:  pos
		data: ast.StmtData{
			for_: ast.ForData{
				cond:      zero
				incr:      ast_ident(code_ast, mlen_tmp, scope_id, pos)
				stmt_body: new_block
				style:     .for_in_range
				ident:     idx_ident
				label:     stmt.data.for_.label
			}
		}
	})
	return stmts
}

// check_for_in_map_idents reports a `for k, v in m` loop variable its body never reads.
fn (c &Cat) check_for_in_map_idents(code_ast &ast.Ast, stmt ast.Stmt, pos w.Pos) bool {
	idents := [2]string{stmt.data.for_.key_ident, stmt.data.for_.ident}
	for _, ident in idents {
		if ident == w.c_ignore_ident {
			continue
		}
		if code_ast.stmt_lookup_ident(stmt.data.for_.stmt_body, ident, ignore_decls: true) == ast.c_nothing {
			c.error_type(code_ast, '(${@code.file}:${@code.line}) `${ident}` is unused in the map loop body. Use `_` instead'@error,
				pos: pos
			)
			return false
		}
	}
	return true
}

// make_map_kv_bind_stmts generates `__p := <kv_fn>(&<map_tmp>, <idx>); <ident> := *(&T(__p))`.
fn (c &Cat) make_map_kv_bind_stmts(code_ast &ast.Ast, ident string, kv_fn string, tmp_prefix string, map_tmp string, idx_ident string, bind_type types.TypeId, storage_type types.TypeId, scope_id string, pos w.Pos) []ast.StmtId {
	stmts := []ast.StmtId{cap: 2, @allocator: c.allocator}
	ptr_tmp := c.facts.intern('${tmp_prefix}${c.rewrite_state.desugar_counter}'@(c.allocator))
	c.rewrite_state.desugar_counter++
	args := []ast.ExprId{cap: 2, @allocator: c.allocator}
	args << ast_addr_of(code_ast, ast_ident(code_ast, map_tmp, scope_id, pos), pos)
	args << ast_ident(code_ast, idx_ident, scope_id, pos)
	call := ast_fn_call(code_ast, kv_fn, args, scope_id, pos)
	stmts << ast_decl_typed(code_ast, ptr_tmp, call, c.void_ref_tid(), scope_id, pos)
	c.upsert_var(scope_id, ptr_tmp, c.void_ref_tid()) or { c.error_type(code_ast, err.msg(), pos: pos) }

	casted := ast_cast(code_ast, c.types_reg.ref_up(storage_type), ast_ident(code_ast, ptr_tmp, scope_id, pos), pos)
	read := ast_value_deref(code_ast, casted, pos)
	if c.types_reg.ident(storage_type) != c.types_reg.ident(bind_type) {
		resolved := c.facts.resolve_type(bind_type, scope_id, ptr: false, alias: true)
		rec := c.types_reg.get(resolved)
		// enum map keys use their integer value
		if rec.kind == .enum_type {
			i64_arg := ast_cast(code_ast, c.types_reg.add_primitive(.i64), read, pos)
			cast_args := []ast.ExprId{cap: 1, @allocator: c.allocator}
			cast_args << i64_arg
			read = ast_fn_call(code_ast, enum_cast_fn_ident(rec.data.en.ident, c.allocator), cast_args, scope_id, pos)
		}
	}
	stmts << ast_decl_typed(code_ast, ident, read, bind_type, scope_id, pos)
	return stmts
}

// make_map_unwrap_if_stmts desugars `if v := m[k] { <body> } [else { ... }]` into an `__map_exists` condition.
fn (c &Cat) make_map_unwrap_if_stmts(code_ast &ast.Ast, if_expr_id ast.ExprId, if_expr ast.Expr, idx ast.Expr, mtype types.TypeId) []ast.StmtId {
	stmts := []ast.StmtId{cap: 2, @allocator: c.allocator}
	body_stmt := code_ast.stmt(if_expr.data.if_.body)
	target := code_ast.expr(idx.data.index.left)
	if body_stmt.kind != .block || target.kind != .ident {
		return stmts
	}
	body_scope := body_stmt.data.block.scope_id
	map_ident := target.data.ident.value
	scope_id := target.data.ident.scope_id
	if body_scope == '' {
		return stmts
	}
	pos := if_expr.pos
	mrec := c.types_reg.get(mtype)
	key_c := c.infer.map_concrete(mrec.data.mp.key_type, scope_id)
	val_c := c.infer.map_concrete(mrec.data.mp.value_type, scope_id)
	if !c.check_map_kv_types(code_ast, key_c, val_c, pos) {
		return stmts
	}

	// `__mif_k := k` *infront* of `if`
	key_store := c.map_key_store(code_ast, idx.data.index.right, key_c, scope_id, pos)
	k_ident := c.facts.intern('__mif_k_${c.rewrite_state.desugar_counter}'@(c.allocator))
	c.rewrite_state.desugar_counter++
	stmts << ast_decl_typed(code_ast, k_ident, key_store.expr, key_store.tid, scope_id, pos)
	c.upsert_var(scope_id, k_ident, key_store.tid) or { c.error_type(code_ast, err.msg(), pos: pos) }

	// `v := *&V(__map_get(&m, &__mif_k, &__mif_z))` (at top of body)
	body_stmts := []ast.StmtId{cap: body_stmt.data.block.body.len + 3, @allocator: c.allocator}
	z_ident := c.facts.intern('__mif_z_${c.rewrite_state.desugar_counter}'@(c.allocator))
	c.rewrite_state.desugar_counter++
	zexpr := c.make_type_default_expr(code_ast, val_c, body_scope)
	c.extract_array_inits_from_expr(code_ast, body_stmts, zexpr, body_scope, bytecode.sizeof_value())
	body_stmts << ast_decl_typed(code_ast, z_ident, zexpr, val_c, body_scope, pos)
	c.upsert_var(body_scope, z_ident, val_c) or { c.error_type(code_ast, err.msg(), pos: pos) }

	r_ident := c.facts.intern('__mif_r_${c.rewrite_state.desugar_counter}'@(c.allocator))
	c.rewrite_state.desugar_counter++
	get_args := []ast.ExprId{cap: 3, @allocator: c.allocator}
	get_args << ast_addr_of(code_ast, ast_ident(code_ast, map_ident, body_scope, pos), pos)
	get_args << ast_addr_of(code_ast, ast_ident(code_ast, k_ident, body_scope, pos), pos)
	get_args << ast_addr_of(code_ast, ast_ident(code_ast, z_ident, body_scope, pos), pos)
	get_call := ast_fn_call(code_ast, w.c_builtin_map_get_fn, get_args, body_scope, pos)
	body_stmts << ast_decl_typed(code_ast, r_ident, get_call, c.void_ref_tid(), body_scope, pos)
	c.upsert_var(body_scope, r_ident, c.void_ref_tid()) or { c.error_type(code_ast, err.msg(), pos: pos) }

	casted := ast_cast(code_ast, c.types_reg.ref_up(val_c), ast_ident(code_ast, r_ident, body_scope, pos), pos)
	body_stmts << ast_decl_typed(code_ast, if_expr.data.if_.unwrap_ident, ast_value_deref(code_ast, casted, pos), val_c, body_scope, pos)
	c.upsert_var(body_scope, if_expr.data.if_.unwrap_ident, val_c) or {
		c.error_type(code_ast, err.msg(), pos: pos)
	}
	append_stmts(body_stmts, body_stmt.data.block.body)
	code_ast.set_stmt(if_expr.data.if_.body, ast.Stmt{
		kind: .block
		pos:  body_stmt.pos
		data: ast.StmtData{
			block: ast.BlockData{
				is_scoped: body_stmt.data.block.is_scoped
				scope_id:  body_scope
				body:      body_stmts
			}
		}
	})

	exists_args := []ast.ExprId{cap: 2, @allocator: c.allocator}
	exists_args << ast_addr_of(code_ast, ast_ident(code_ast, map_ident, scope_id, pos), pos)
	exists_args << ast_addr_of(code_ast, ast_ident(code_ast, k_ident, scope_id, pos), pos)
	exists_call := ast_fn_call(code_ast, w.c_builtin_map_exists_fn, exists_args, scope_id, pos)
	new_if := ast.Expr{
		kind: .if_expr
		pos:  if_expr.pos
		data: ast.ExprData{
			if_: ast.IfExprData{
				is_expr:      if_expr.data.if_.is_expr
				match_expr:   if_expr.data.if_.match_expr
				cond:         exists_call
				body:         if_expr.data.if_.body
				else_id:      if_expr.data.if_.else_id
				unwrap_ident: ''
				elseif:       if_expr.data.if_.elseif
			}
		}
	}
	code_ast.set_expr(if_expr_id, new_if)
	c.rewrite_map_in_if_expr(code_ast, new_if)
	return stmts
}

// map_field_bytes returns the native byte size used to store a key/value of (resolved) type `tid`.
// map_field_bytes returns the native (C-ABI) byte size of a key or value.
// VM and C backends store them in C-ABI layout style
fn (c &Cat) map_field_bytes(tid types.TypeId) int {
	if c.types_reg.kind_of(c.types_reg.unwrap_alias(tid)) == .string_type {
		return c.layout.size_of(c.types_reg, tid)
	}
	if prim := c.types_reg.native_scalar_prim(tid) {
		return c.layout.size_of(c.types_reg, c.types_reg.add_primitive(prim))
	}
	return c.c_inline_size(tid)
}

fn (c &Cat) c_inline_size(tid types.TypeId) int {
	return c.layout.size_of(c.types_reg, c.c_concrete_type(tid))
}

// c_concrete_type returns `tid` in its C form.
// So (nested) `Array`/`Map` types are replaced by the builtin `array`/`map` *struct* types that cgen currently embed
// by value. Without this, `size_of` is wrong for array/map fields.
fn (c &Cat) c_concrete_type(tid types.TypeId) types.TypeId {
	gscope := w.c_global_ident
	// Substitute after resolving so alias/reference resolving *to* an `[]T`/`#[K]V` is replaced by builtin struct too...
	resolved := c.c_builtin_struct_for(c.facts.resolve_type(tid, gscope, ptr: false, alias: true, nested: true))
	rec := c.types_reg.get(resolved)
	if rec.kind == .struct_type || rec.kind == .union_type {
		fields := []types.TypeField{cap: rec.data.st.fields.len, @allocator: c.allocator}
		changed := false
		field_scope := if rec.data.st.scope_id != '' {
			rec.data.st.scope_id
		} else {
			w.c_global_ident
		}
		for _, fld in rec.data.st.fields {
			ftid := c.c_concrete_field_type(fld.tid, field_scope)
			if ftid != fld.tid {
				changed = true
			}
			fields << types.TypeField{
				ident:        fld.ident
				tid:          ftid
				default_expr: fld.default_expr
			}
		}
		if !changed {
			// NOTE: the host builds a new by-value type every time; the port interns, so it
			// hands the existing TypeId back when nothing substitutes
			fields.free()
			return resolved
		}
		return c.types_reg.add(types.TypeRec{
			kind: rec.kind
			refs: rec.refs
			data: types.TypeData{
				st: types.StructData{
					ident:      rec.data.st.ident
					scope_id:   rec.data.st.scope_id
					fields:     fields
					is_foreign: rec.data.st.is_foreign
				}
			}
		})
	}
	if rec.kind == .fixed_array {
		value_type := c.c_concrete_field_type(rec.data.fa.value_type, w.c_global_ident)
		if value_type == rec.data.fa.value_type {
			return resolved
		}
		return c.types_reg.add_fixed_array(value_type, rec.data.fa.len, rec.data.fa.len_expr)
	}
	return resolved
}

fn (c &Cat) c_builtin_struct_for(tid types.TypeId) types.TypeId {
	gscope := w.c_global_ident
	rec := c.types_reg.get(tid)
	if rec.refs > 0 {
		return tid
	}
	if rec.kind == .map_type {
		st := c.facts.find_type(w.c_builtin_map_ident, gscope)
		if st > 0 {
			return c.facts.resolve_type(st, gscope, ptr: false, alias: true, nested: true)
		}
	} else if rec.kind == .array {
		st := c.facts.find_type(w.c_builtin_array_ident, gscope)
		if st > 0 {
			return c.facts.resolve_type(st, gscope, ptr: false, alias: true, nested: true)
		}
	}
	return tid
}

fn (c &Cat) c_concrete_field_type(ftid types.TypeId, scope_id string) types.TypeId {
	// NOTE: the host resolves nested types up front (`resolve_type(nested: true)` rebuilds
	// the whole tree); the port resolves on demand, so every field resolves here, in the
	// scope that declares it - a named type that reaches `DataLayout.size_of` unresolved panics
	resolved := c.resolve_field_type_anywhere(ftid, scope_id)
	rec := c.types_reg.get(resolved)
	if rec.refs > 0 {
		return resolved
	}
	if rec.kind == .array || rec.kind == .map_type || rec.kind == .struct_type || rec.kind == .union_type
		|| rec.kind == .fixed_array {
		return c.c_concrete_type(resolved)
	}
	return resolved
}

// resolve_field_type_anywhere resolves `tid` from `scope_id`, falling back to the merged
// module scopes.
// NOTE: the host's field types are resolved by value on the type object, so it never looks a
// field type up again. The port keeps them as TypeIds that resolve on demand, and a builtin
// struct's field can name a type from another module (`map.allocator` is `mem.Allocator`).
fn (c &Cat) resolve_field_type_anywhere(tid types.TypeId, scope_id string) types.TypeId {
	resolved := c.facts.resolve_type(tid, scope_id, ptr: false, alias: true)
	rec := c.types_reg.get(resolved)
	if rec.kind != .deferred && rec.kind != .tref {
		return resolved
	}
	ident := rec.data.named.ident
	for _, m in c.facts.modules {
		mod_scope := if m.alias_name == '' {
			w.c_global_ident
		} else {
			c.facts.intern('${w.c_global_ident}.${m.alias_name}'@(c.allocator))
		}
		found := c.facts.find_type(ident, mod_scope)
		if mod_scope == 'global.mem' {
			for si, sc in c.facts.scopes {
				if sc.name != 'global.mem' {
					continue
				}
				for _, o in sc.objects {}
			}
		}
		probe := c.facts.find_in_scope(ident, mod_scope)
		otid := if probe.found() { c.facts.object_at(probe.si, probe.oi).tid } else { -99 }
		okind := if probe.found() { int(c.facts.object_at(probe.si, probe.oi).kind) } else { -99 }
		if found > 0 {
			return c.types_reg.with_refs(found, c.types_reg.refs(found) + rec.refs)
		}
	}
	return resolved
}

// map_key_kind returns the `key_kind` tag for `__new_map` given the (resolved) key type.
fn (c &Cat) map_key_kind(tid types.TypeId) int {
	if c.types_reg.kind_of(c.types_reg.unwrap_alias(tid)) == .string_type {
		return w.c_map_key_kind_string
	}
	return w.c_map_key_kind_int
}

fn (c &Cat) check_map_kv_types(code_ast &ast.Ast, key_c types.TypeId, val_c types.TypeId, pos w.Pos) bool {
	if !c.rewrite_state.is_comptime_compile {
		if d := c.first_deferred(key_c) {
			c.error_type(code_ast, 'unknown map key type `${c.types_reg.get(d).data.named.ident}`'@error,
				pos: pos
			)
			return false
		}
		if d := c.first_deferred(val_c) {
			c.error_type(code_ast, 'unknown map value type `${c.types_reg.get(d).data.named.ident}`'@error,
				pos: pos
			)
			return false
		}
	}
	if c.types_reg.is_ref(key_c) {
		c.error_type(code_ast, '(${@code.file}:${@code.line}) map keys of reference type ("${c.types_reg.ident(key_c)}") are not supported'@error,
			pos: pos
		)
		return false
	}
	return true
}

// first_deferred returns the first *unresolved* named type in `tid`'s tree, or `none`.
// NOTE: the host's `Type.first_deferred` answers for `Deferred` only, the port's
// `first_named_ref` also walks to a `TRef` (a named type that did resolve).
fn (c &Cat) first_deferred(tid types.TypeId) ?types.TypeId {
	d := c.types_reg.first_named_ref(tid) or { return none }
	if c.types_reg.kind_of(d) != .deferred {
		return none
	}
	return d
}

fn (c &Cat) map_key_store_type(key_c types.TypeId, scope_id string) types.TypeId {
	resolved := c.facts.resolve_type(key_c, scope_id, ptr: false, alias: true)
	rec := c.types_reg.get(resolved)
	if rec.kind == .enum_type {
		// enum map keys use their integer value
		return c.types_reg.add_primitive(rec.data.en.as_prim)
	}
	return key_c
}

// map_key_store returns `key_expr` cast to the type its key is stored as, and that type.
// NOTE: port: W has no tuples
fn (c &Cat) map_key_store(code_ast &ast.Ast, key_expr ast.ExprId, key_c types.TypeId, scope_id string, pos w.Pos) MapKeyStoreRetRes {
	store := c.map_key_store_type(key_c, scope_id)
	if c.types_reg.ident(store) != c.types_reg.ident(key_c) {
		return MapKeyStoreRetRes{
			expr: ast_cast(code_ast, store, key_expr, pos)
			tid:  store
		}
	}
	return MapKeyStoreRetRes{
		expr: key_expr
		tid:  key_c
	}
}

struct MapKeyStoreRetRes {
	expr ast.ExprId
	tid  types.TypeId
}
