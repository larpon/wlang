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

// hint_literal_elem_types hints `target` element types to untyped array or map literal `expr_id`.
fn (mut c Cat) hint_literal_elem_types(mut code_ast ast.AST, expr_id ast.ExprId, target types.Type, key ScopeKey) {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	if expr !is ast.ArrayInitExpr && expr !is ast.MapInitExpr {
		return
	}
	resolved := c.facts.resolve_type(c.resolve_type(target, key), key, alias: true)
	if resolved.refs() > 0 {
		return
	}
	literal := c.infer_type_from_expr(code_ast, key, expr) or { return }
	if !c.untyped_literal_fits(literal, resolved, key) {
		return
	}
	match expr {
		ast.ArrayInitExpr {
			if expr.is_fixed || expr.exprs.len == 0 || !expr.type.is_unknown()
				|| resolved !is types.Array {
				return
			}
			elem := (resolved as types.Array).value_type
			code_ast.set_expr(expr_id, ast.ArrayInitExpr{
				...expr
				type: elem
			})
			for elem_id in expr.exprs {
				c.hint_literal_elem_types(mut code_ast, elem_id, elem, key)
			}
		}
		ast.MapInitExpr {
			if expr.kv_exprs.len == 0 || !expr.key_type.is_unknown() || resolved !is types.Map {
				return
			}
			m := resolved as types.Map
			code_ast.set_expr(expr_id, ast.MapInitExpr{
				...expr
				key_type:   m.key_type
				value_type: m.value_type
			})
			for kv in expr.kv_exprs {
				c.hint_literal_elem_types(mut code_ast, kv.key, m.key_type, key)
				c.hint_literal_elem_types(mut code_ast, kv.value, m.value_type, key)
			}
		}
		else {}
	}
}

fn (c &Cat) untyped_literal_fits(literal types.Type, target types.Type, key ScopeKey) bool {
	if literal.default_type().ident() == literal.ident() {
		return false
	}
	return c.untyped_fits(literal, target, key)
}

fn (c &Cat) untyped_fits(literal types.Type, target types.Type, key ScopeKey) bool {
	exp := c.facts.resolve_type(c.resolve_type(target, key), key, alias: true)
	if kind := literal.untyped_kind() {
		return exp.accepts_untyped(kind)
	}
	if literal is types.Array && exp is types.Array && exp.refs == 0 {
		return c.untyped_fits(literal.value_type, exp.value_type, key)
	}
	if literal is types.Map && exp is types.Map && exp.refs == 0 {
		keys_fit := c.untyped_fits(literal.key_type, exp.key_type, key)
		values_fit := c.untyped_fits(literal.value_type, exp.value_type, key)
		return keys_fit && values_fit
	}
	return literal.can_be_assigned_to(exp)
}
