// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.types

$if time_cat ? || time_all ? {
	import time
}

// comptime_checker runs CAT checks that can be done *before* the `comptime` stage.
// Aka. "pre-comptime"
// NOTE: there should never be redundant checks run here and in the final checker stage.
// See also: @Cat.checker
fn (mut c Cat) comptime_checker(mut code_ast ast.AST, config CheckerConfig) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}

	c.check_comptime_body(mut code_ast, code_ast.body)
}

// check_comptime_body checks every statement in `body` once.
fn (mut c Cat) check_comptime_body(mut code_ast ast.AST, body []ast.StmtId) {
	for stmt_id in body {
		c.check_comptime_stmt(mut code_ast, code_ast.stmt(stmt_id))
	}
}

fn (mut c Cat) check_comptime_stmt(mut code_ast ast.AST, stmt ast.Stmt) {
	match stmt {
		ast.DeclStmt {
			val := code_ast.expr(stmt.value)
			if val is ast.FnExpr {
				if val.foreign != none {
					return
				}
				c.check_primitive_receiver(mut code_ast, val)
				saved := c.checker.current_fn_return_type
				c.checker.current_fn_return_type = val.return_type
				block := code_ast.stmt(val.body)
				if block is ast.BlockStmt {
					c.check_comptime_body(mut code_ast, block.body)
				}
				c.checker.current_fn_return_type = saved
			}
		}
		ast.UnionOrStructDeclStmt {
			kind := if stmt.is_union { 'union' } else { 'struct' }
			c.check_type_decl_case(mut code_ast, kind, stmt.ident, stmt.pos)
		}
		ast.EnumDeclStmt {
			c.check_type_decl_case(mut code_ast, 'enum', stmt.ident, stmt.pos)
		}
		ast.AliasDeclStmt {
			c.check_type_decl_case(mut code_ast, 'alias', stmt.ident, stmt.pos)
		}
		ast.BlockStmt {
			c.check_comptime_body(mut code_ast, stmt.body)
		}
		ast.ForStmt {
			c.check_comptime_stmt(mut code_ast, code_ast.stmt(stmt.body))
		}
		ast.ContextPushStmt {
			c.check_comptime_stmt(mut code_ast, code_ast.stmt(stmt.body))
		}
		ast.ExprStmt {
			c.check_comptime_expr(mut code_ast, code_ast.expr(stmt.expr))
		}
		ast.ReturnStmt {
			c.check_return_stmt(mut code_ast, stmt)
		}
		else {}
	}
}

fn (mut c Cat) check_comptime_expr(mut code_ast ast.AST, expr ast.Expr) {
	match expr {
		ast.IfExpr {
			c.check_comptime_stmt(mut code_ast, code_ast.stmt(expr.body))
			for elseif in expr.elseif {
				c.check_comptime_stmt(mut code_ast, code_ast.stmt(elseif.body))
			}
			if expr.else != ast.c_nothing {
				c.check_comptime_stmt(mut code_ast, code_ast.stmt(expr.else))
			}
		}
		else {}
	}
}

// is_input_from_builtin returns `true` if the source at `input_id` stems from the W `builtin` module path.
// OPTIMIZE: this is probably a shit heuristic, `contains` scan is clumsy, consider caching a per-input flag.
fn (c &Cat) is_input_from_builtin(input_id int) bool {
	input := c.facts.get_input(input_id) or { return false }
	return input.type == .file && input.source.contains('/modules/builtin/')
}

// check_primitive_receiver checks that methods on a primitive type receiver
// (e.g. `fn (n int) ...`) are only declared in the W `builtin` module.
fn (c &Cat) check_primitive_receiver(mut code_ast ast.AST, fn_expr ast.FnExpr) {
	if !fn_expr.is_method {
		return
	}
	receiver := fn_expr.receiver() or { return }
	recv_type := if receiver.type is types.Pointer {
		(receiver.type as types.Pointer).type
	} else {
		receiver.type
	}
	if recv_type !is types.Primitive {
		return
	}
	if c.is_input_from_builtin(fn_expr.pos.input_id) {
		return
	}
	prim := recv_type as types.Primitive
	code_ast.errors << w.make_error(.cat, 'methods on primitive type `${prim.ident()}` are only allowed in the `builtin` module',
		pos:     fn_expr.pos
		details: w.Details{
			text: 'A method on an `alias` is an alternative. For example: `alias My${prim.ident().capitalize()} = ${prim.ident()}; fn (n My${prim.ident().capitalize()}) x2() { ... }`'
		}
	)
}

// check_type_decl_case checks for PascalCase names of complex types (struct, union, enum, alias etc.).
// lowercase names are only accepted if the type is from the W `builtin` module.
fn (c &Cat) check_type_decl_case(mut code_ast ast.AST, kind string, ident string, pos w.Pos) {
	if ident.starts_with_capital() {
		return
	}
	if w.is_complex_type_ident(ident) {
		return
	}
	if c.is_input_from_builtin(pos.input_id) {
		return
	}
	code_ast.errors << w.make_error(.cat, '${kind} `${ident}` must use PascalCase (e.g. `${ident.capitalize()}`)',
		pos: pos
	)
}

// check_return_stmt checks that a `return <expr>` can be assigned to its enclosing function's declared return type.
fn (c &Cat) check_return_stmt(mut code_ast ast.AST, stmt ast.ReturnStmt) {
	expected := c.checker.current_fn_return_type or { return }
	if stmt.expr == ast.c_nothing {
		return
	}
	if expected is types.Void {
		return
	}
	expr := code_ast.expr(stmt.expr)
	actual := c.infer_type(code_ast, expr) or { return }
	if !actual.can_be_assigned_to(expected) {
		code_ast.errors << w.make_error(.cat, 'cannot return value of type `${actual.ident()}` from function declared to return `${expected.ident()}`. Use an explicit cast like `${expected.ident()}(<expr>)`',
			pos: stmt.pos
		)
	}
}
