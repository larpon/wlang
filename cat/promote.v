// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.facts as _ { ScopeKey }
import w.types

// fit_literals_to_target fit a number literal `expr_id` into `target` resolving their final type.
//
// Number literals like `1.5` and `1` is untyped until they "fit" into e.g. a variable or argument.
// So this type-"fit" help all backends figure out what to do with the literal.
fn (mut c Cat) fit_literals_to_target(mut code_ast ast.AST, expr_id ast.ExprId, target types.Type) {
	if expr_id == ast.c_nothing {
		return
	}
	prim := target.primitive() or { return }
	if !w.is_number_kind(prim) {
		return
	}
	if prim == .f32 || prim == .f64 {
		c.make_int_literals_float(mut code_ast, expr_id)
	}
	c.set_literal_type(mut code_ast, expr_id, prim)
}

// set_literal_type sets `prim` as type for number literal `expr_id`.
fn (c &Cat) set_literal_type(mut code_ast ast.AST, expr_id ast.ExprId, prim w.Type) {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.BasicLitExpr {
			if expr.kind == .float || expr.kind == .integer {
				code_ast.set_expr(expr_id, ast.BasicLitExpr{
					...expr
					type: prim
				})
			}
		}
		ast.GroupExpr {
			c.set_literal_type(mut code_ast, expr.expr, prim)
		}
		ast.PrefixExpr {
			if expr.operator.kind in [.dash, .plus]! {
				c.set_literal_type(mut code_ast, expr.right, prim)
			}
		}
		ast.InfixExpr {
			if expr.operator.kind in [.plus, .dash, .star, .slash, .mod]! {
				c.set_literal_type(mut code_ast, expr.left, prim)
				c.set_literal_type(mut code_ast, expr.right, prim)
			}
		}
		else {}
	}
}

fn (mut c Cat) make_int_literals_float(mut code_ast ast.AST, expr_id ast.ExprId) {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.BasicLitExpr {
			if expr.kind == .integer {
				code_ast.set_expr(expr_id, ast.BasicLitExpr{
					...expr
					kind: .float
				})
			}
		}
		ast.GroupExpr {
			c.make_int_literals_float(mut code_ast, expr.expr)
		}
		ast.PrefixExpr {
			if expr.operator.kind in [.dash, .plus]! {
				c.make_int_literals_float(mut code_ast, expr.right)
			}
		}
		ast.InfixExpr {
			if expr.operator.kind in [.plus, .dash, .star, .slash, .mod]! {
				c.make_int_literals_float(mut code_ast, expr.left)
				c.make_int_literals_float(mut code_ast, expr.right)
			}
		}
		else {}
	}
}

fn (mut c Cat) fit_call_arg_literals(mut code_ast ast.AST, expr ast.CallExpr) {
	fn_type := c.resolve_call_fn_type(code_ast, expr) or { return }
	key := ScopeKey.from_id(expr.scope_id)
	for arg_idx, arg_id in expr.args {
		if arg_idx >= fn_type.params.len {
			break
		}
		param_type := c.facts.resolve_type(fn_type.params[arg_idx].type, key)
		c.fit_literals_to_target(mut code_ast, arg_id, param_type)
	}
}

fn (mut c Cat) fit_init_field_literals(mut code_ast ast.AST, expr ast.UnionOrStructInitExpr) {
	key := ScopeKey.from_id(expr.origin_scope_id)
	type_opt, _ := c.facts.find_type(expr.type_ident, key)
	t := type_opt or { return }
	resolved := c.facts.resolve_type(t, key, alias: true)
	for kv in expr.fields {
		key_expr := code_ast.expr(kv.key)
		if key_expr !is ast.IdentExpr {
			continue
		}
		field_ident := (key_expr as ast.IdentExpr).value
		field_type := match resolved {
			types.Struct {
				if !resolved.has_field(field_ident) {
					continue
				}
				resolved.get_field_type(field_ident)
			}
			types.Union {
				if !resolved.has_field(field_ident) {
					continue
				}
				resolved.get_field_type(field_ident)
			}
			else {
				continue
			}
		}
		c.fit_literals_to_target(mut code_ast, kv.value, c.facts.resolve_type(field_type,
			key))
	}
}
