// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.parser
import w.types
import w.facts as _ { ScopeKey }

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

const c_tmp_assert_prefix = '__assert_'

@[params]
struct RewriteAssertsConfig {
	unresolved bool
}

// rewrite_asserts rewrites every `assert` of `code_ast` where the operands are resolved.
fn (mut c Cat) rewrite_asserts(mut code_ast ast.AST, config RewriteAssertsConfig) {
	for id in 0 .. code_ast.stmts.len {
		stmt := code_ast.stmts[id]
		if stmt is ast.AssertStmt {
			c.rewrite_assert(mut code_ast, ast.StmtId(id), stmt, config)
		}
	}
}

// rewrite_assert rewrites `assert` `stmt_id`.
fn (mut c Cat) rewrite_assert(mut code_ast ast.AST, stmt_id ast.StmtId, stmt ast.AssertStmt, config RewriteAssertsConfig) {
	pos := stmt.pos
	scope_id := stmt.scope_id
	key := ScopeKey.from_id(scope_id)
	mut body := []ast.StmtId{}
	mut values := []ast.ExprId{}
	cond := code_ast.expr(stmt.expr)
	c.check_operand(mut code_ast, stmt.expr, .boolean, 'the `assert` condition', cond.pos_bug())
	mut operand_types := []types.Type{}
	if cond is ast.InfixExpr && cond.operator.kind in [.eq, .ne, .lt, .gt, .le, .ge] {
		for operand in [cond.left, cond.right] {
			if assert_is_context_typed(code_ast, operand) {
				operand_types << types.c_type_unknown
				continue
			}
			t := c.infer_type_from_expr(code_ast, key, code_ast.expr(operand)) or {
				types.c_type_unknown
			}
			resolved := c.map_concrete(t, key)
			if resolved.is_unknown() || resolved is types.Deferred || resolved is types.PolyParam {
				if !config.unresolved {
					return
				}
				// TODO: an operand type that never resolves reports no values
				operand_types.clear()
				break
			}
			operand_types << resolved
		}
	}
	if cond is ast.InfixExpr && operand_types.len == 2 {
		operands := [cond.left, cond.right]
		mut new_operands := []ast.ExprId{}
		for i, operand in operands {
			if operand_types[i].is_unknown() {
				new_operands << operand
				mut f := ast.Fmt{}
				values << ast_literal(mut code_ast, .string, f.expr(&code_ast, operand),
					pos)
				continue
			}
			tmp := '${c_tmp_assert_prefix}${c.temp_id(code_ast)}'

			operand_expr := code_ast.expr(operand)
			body << if operand_expr is ast.CallExpr || operand_expr is ast.CastExpr {
				ast_decl(mut code_ast, tmp, operand, scope_id, pos)
			} else {
				ast_decl_typed(mut code_ast, tmp, operand, operand_types[i], scope_id,
					pos)
			}
			c.upsert_var(scope_id, tmp, operand_types[i]) or {
				c.error_type(mut code_ast, err.msg(), pos: pos)
			}
			new_operands << ast_ident(mut code_ast, tmp, scope_id, pos)
			mut value := ast_ident(mut code_ast, tmp, scope_id, pos)
			if operand_types[i].is_ref() {
				// pointers compares by address
				value = ast_cast(mut code_ast, types.Type(types.Void{ refs: 1 }), value,
					pos)
			}
			c.facts.stats.desugar.string_inter_expr++
			values << code_ast.make_expr(ast.StringInterLitExpr{
				pos:      pos
				scope_id: scope_id
				values:   ['', '']
				expr_ids: [value]
				fmts:     ['']
			})
		}
		code_ast.set_expr(stmt.expr, ast.InfixExpr{
			...cond
			left:  new_operands[0]
			right: new_operands[1]
		})
	} else {
		values << ast_literal(mut code_ast, .string, '', pos)
		values << ast_literal(mut code_ast, .string, '', pos)
	}
	msg := if stmt.message != ast.c_nothing {
		stmt.message
	} else {
		ast_literal(mut code_ast, .string, '', pos)
	}
	mut report := []ast.StmtId{}
	if stmt.report == .exit {
		input := c.facts.get_input(pos.input_id) or { w.Input{} }
		file := if input.type == .file {
			input.source.all_after_last('/').all_after_last('\\')
		} else {
			'<memory>'
		}
		report << ast_expr_stmt(mut code_ast, ast_fn_call(mut code_ast, w.c_assert_failed_fn,
			[
			ast_literal(mut code_ast, .string, '${file}:${pos.line}', pos),
			ast_literal(mut code_ast, .string, stmt.fn_name, pos),
			ast_literal(mut code_ast, .string, stmt.src, pos),
			values[0],
			values[1],
			msg,
		], scope_id, pos), pos)
	} else {
		report_fn := if stmt.report == .test_exit { 'assert_fail_exit' } else { 'assert_fail' }
		callee := ast_member(mut code_ast, ast_ident(mut code_ast, parser.c_test_module,
			scope_id, pos), report_fn, scope_id, pos)
		report << ast_expr_stmt(mut code_ast, ast_call(mut code_ast, callee, [
			ast_literal(mut code_ast, .integer, '${pos.line}', pos),
			ast_literal(mut code_ast, .string, stmt.fn_name, pos),
			ast_literal(mut code_ast, .string, stmt.src, pos),
			values[0],
			values[1],
			msg,
		], scope_id, pos), pos)
		if stmt.report == .test_return {
			report << code_ast.make_stmt(ast.ReturnStmt{
				pos: pos
			})
		}
	}
	body << ast_expr_stmt(mut code_ast, code_ast.make_expr(ast.IfExpr{
		pos:  pos
		cond: ast_not(mut code_ast, code_ast.make_expr(ast.GroupExpr{
			pos:  pos
			expr: stmt.expr
		}), pos)
		body: code_ast.make_stmt(ast.BlockStmt{
			pos:       pos
			body:      report
			is_scoped: false
			scope_id:  scope_id
		})
	}), pos)
	code_ast.set_stmt(stmt_id, ast.BlockStmt{
		pos:       pos
		body:      body
		is_scoped: false
		scope_id:  scope_id
	})
}

// assert_is_context_typed returns `true` for a number, rune, enum value or `nil`/`none` literal.
fn assert_is_context_typed(code_ast &ast.AST, id ast.ExprId) bool {
	expr := code_ast.expr(id)
	return match expr {
		ast.NilExpr, ast.EnumValueExpr { true }
		ast.BasicLitExpr { expr.kind in [.integer, .float, .rune] }
		ast.PrefixExpr { assert_is_context_typed(code_ast, expr.right) }
		ast.GroupExpr { assert_is_context_typed(code_ast, expr.expr) }
		else { false }
	}
}
