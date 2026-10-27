// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.parser
$import w.types

// Intern machinery of W's `assert` statement
//
// CAT rewrite all `assert` after types and operands are resolved - this means no backend has assert code:
// ```
// {
// 	__assert_<n> :<left type>: <left>
// 	__assert_<n + 1> :<right type>: <right>
// 	if !(__assert_<n> <op> __assert_<n + 1>) {
// 		__assert_failed('<file>:<line>', '<fn>', '<src>', '${__assert_<n>}', '${__assert_<n + 1>}', <message>)
// 	}
// }
// ```
// Each operand is suppossed to only evaluated once.
//
// `_test.w` files use `w.test` module for the output (`ast.AssertReport`)

c_tmp_assert_prefix :: '__assert_'

@[params]
struct RewriteAssertsConfig {
	unresolved bool
}

// rewrite_asserts rewrites every `assert` of `code_ast` where the operands are resolved.
fn (c &Cat) rewrite_asserts(code_ast &ast.Ast, config RewriteAssertsConfig) {
	for id := ast.StmtId(0); id < code_ast.stmts.len; id++ {
		if code_ast.stmts[id].kind == .assert_stmt {
			c.rewrite_assert(code_ast, id, config)
		}
	}
}

// rewrite_assert rewrites `assert` `stmt_id`.
fn (c &Cat) rewrite_assert(code_ast &ast.Ast, stmt_id ast.StmtId, config RewriteAssertsConfig) {
	al := c.allocator
	stmt := code_ast.stmt(stmt_id)
	a := stmt.data.es
	pos := stmt.pos
	scope_id := a.scope_id
	body := []ast.StmtId{@allocator: code_ast.allocator}
	values := []ast.ExprId{@allocator: code_ast.allocator}
	cond := code_ast.expr(a.expr)
	c.check_operand(code_ast, a.expr, .boolean, 'the `assert` condition', cond.pos)
	op := cond.data.infix.operator.kind
	operand_tids := []types.TypeId{@allocator: al}
	defer {
		values.free()
		operand_tids.free()
	}
	if cond.kind == .infix && (op == .eq || op == .ne || op == .lt || op == .gt || op == .le || op == .ge) {
		operands := [cond.data.infix.left, cond.data.infix.right]
		defer {
			operands.free()
		}
		for _, operand in operands {
			if assert_is_context_typed(code_ast, operand) {
				operand_tids << types.c_tid_nothing
				continue
			}
			t := c.infer.infer_type_from_expr(code_ast, scope_id, operand) or { types.c_tid_nothing }
			resolved := if t == types.c_tid_nothing { t } else { c.infer.map_concrete(t, scope_id) }
			kind := c.types_reg.kind_of(resolved)
			if resolved == types.c_tid_nothing || c.types_reg.is_unknown(resolved) || kind == .deferred || kind == .poly_param {
				if !config.unresolved {
					return
				}
				// TODO: an operand type that never resolves reports no values
				operand_tids.clear()
				break
			}
			operand_tids << resolved
		}
	}
	if cond.kind == .infix && operand_tids.len == 2 {
		operands := [cond.data.infix.left, cond.data.infix.right]
		new_operands := []ast.ExprId{cap: 2, @allocator: code_ast.allocator}
		defer {
			operands.free()
			new_operands.free()
		}
		for i, operand in operands {
			if operand_tids[i] == types.c_tid_nothing {
				new_operands << operand
				f := ast.Fmt{
					types_reg: c.types_reg
					allocator: al
				}

				// TODO: memory management: `Fmt.expr` can return a static string (`nil`)
				values << ast_literal(code_ast, .string, f.expr(code_ast, operand).clone(code_ast.allocator), pos)
				continue
			}
			tmp := c.facts.intern('${c_tmp_assert_prefix}${c.temp_id(code_ast)}'@(al))

			operand_kind := code_ast.expr(operand).kind
			body << if operand_kind == .call || operand_kind == .cast_expr {
				ast_decl(code_ast, tmp, operand, scope_id, pos)
			} else {
				ast_decl_typed(code_ast, tmp, operand, operand_tids[i], scope_id, pos)
			}
			c.upsert_var(scope_id, tmp, operand_tids[i]) or { c.error_type(code_ast, err.msg(), pos: pos) }
			new_operands << ast_ident(code_ast, tmp, scope_id, pos)
			value := ast_ident(code_ast, tmp, scope_id, pos)
			if c.types_reg.is_ref(operand_tids[i]) {
				// pointers compares by address
				value = ast_cast(code_ast, c.types_reg.with_refs(c.types_reg.tid_void(), 1), value, pos)
			}
			strs := []string{cap: 2, @allocator: code_ast.allocator}
			strs << ''
			strs << ''
			exprs := []ast.ExprId{cap: 1, @allocator: code_ast.allocator}
			exprs << value
			fmts := []string{cap: 1, @allocator: code_ast.allocator}
			fmts << ''
			c.facts.stats.desugar.string_inter_expr++
			values << code_ast.make_expr(ast.Expr{
				kind: .string_inter
				pos:  pos
				data: ast.ExprData{
					sinter: code_ast.add_sinter_data(ast.StringInterData{
						scope_id: scope_id
						strs:     strs
						exprs:    exprs
						fmts:     fmts
					})
				}
			})
		}
		cond.data.infix.left = new_operands[0]
		cond.data.infix.right = new_operands[1]
		code_ast.set_expr(a.expr, cond)
	} else {
		values << ast_literal(code_ast, .string, '', pos)
		values << ast_literal(code_ast, .string, '', pos)
	}
	msg := if a.message != ast.c_nothing { a.message } else { ast_literal(code_ast, .string, '', pos) }
	args := []ast.ExprId{cap: 6, @allocator: code_ast.allocator}
	callee := ast.c_nothing
	if a.report == .exit {
		input := c.facts.get_input(pos.input_id) or { w.Input{} }
		file := '<memory>'
		if input.type == .file {
			unix_base := input.source.all_after_last('/', al)
			file = unix_base.all_after_last('\\', al)
			al.free(unix_base.str)
		}
		callee = ast_ident(code_ast, w.c_assert_failed_fn, scope_id, pos)
		args << ast_literal(code_ast, .string, '${file}:${pos.line}'@(code_ast.allocator), pos)
		if input.type == .file {
			al.free(file.str)
		}
	} else {
		report_fn := if a.report == .test_exit { 'assert_fail_exit' } else { 'assert_fail' }
		callee = ast_member(code_ast, ast_ident(code_ast, parser.c_test_module, scope_id, pos), report_fn, scope_id, pos)
		args << ast_literal(code_ast, .integer, '${pos.line}'@(code_ast.allocator), pos)
	}
	args << ast_literal(code_ast, .string, a.fn_name, pos)
	args << ast_literal(code_ast, .string, a.src, pos)
	args << values[0]
	args << values[1]
	args << msg
	report := []ast.StmtId{cap: 2, @allocator: code_ast.allocator}
	report << ast_expr_stmt(code_ast, ast_call(code_ast, callee, args, scope_id, pos), pos)
	if a.report == .test_return {
		report << code_ast.make_stmt(ast.Stmt{
			kind: .return_stmt
			pos:  pos
			data: ast.StmtData{
				es: ast.ExprStmtData{expr: ast.c_nothing}
			}
		})
	}
	group := code_ast.make_expr(ast.Expr{
		kind: .group
		pos:  pos
		data: ast.ExprData{
			group: ast.GroupData{left: a.expr}
		}
	})
	body << ast_expr_stmt(code_ast, code_ast.make_expr(ast.Expr{
		kind: .if_expr
		pos:  pos
		data: ast.ExprData{
			if: ast.IfExprData{
				cond: ast_not(code_ast, group, pos)
				body: code_ast.make_stmt(ast.Stmt{
					kind: .block
					pos:  pos
					data: ast.StmtData{
						block: ast.BlockData{
							body:      report
							is_scoped: false
							scope_id:  scope_id
						}
					}
				})
			}
		}
	}), pos)
	code_ast.set_stmt(stmt_id, ast.Stmt{
		kind: .block
		pos:  pos
		data: ast.StmtData{
			block: ast.BlockData{
				body:      body
				is_scoped: false
				scope_id:  scope_id
			}
		}
	})
}

// assert_is_context_typed returns `true` for a number, rune, enum value or `nil`/`none` literal.
fn assert_is_context_typed(code_ast &ast.Ast, id ast.ExprId) bool {
	expr := code_ast.expr(id)
	if expr.kind == .nil_lit || expr.kind == .enum_value {
		return true
	}
	if expr.kind == .basic_lit {
		k := expr.data.lit.lit_kind
		return k == .integer || k == .float || k == .rune
	}
	if expr.kind == .prefix {
		return assert_is_context_typed(code_ast, expr.data.prefix.right)
	}
	if expr.kind == .group {
		return assert_is_context_typed(code_ast, expr.data.group.left)
	}
	return false
}
