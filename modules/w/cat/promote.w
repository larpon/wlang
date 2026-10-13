// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w.ast
$import w.types

// fit_literals_to_target fit a number literal `expr_id` into `target` resolving their final type.
//
// Number literals like `1.5` and `1` is untyped until they "fit" into e.g. a variable or argument.
// So this type-"fit" help all backends figure out what to do with the literal.
fn (c &Cat) fit_literals_to_target(code_ast &ast.Ast, expr_id ast.ExprId, target types.TypeId) {
	if expr_id == ast.c_nothing || target <= 0 {
		return
	}
	rec := c.types_reg.get(target)
	if rec.refs > 0 || rec.kind != .primitive {
		return
	}
	prim := rec.data.prim.prim
	if !types.prim_is_number(prim) {
		return
	}
	if prim == .f32 || prim == .f64 {
		c.make_int_literals_float(code_ast, expr_id)
	}
	c.set_literal_type(code_ast, expr_id, prim)
}

// set_literal_type sets `prim` as type for number literal `expr_id`.
fn (c &Cat) set_literal_type(code_ast &ast.Ast, expr_id ast.ExprId, prim types.Prim) {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	match expr.kind {
		.basic_lit {
			if expr.data.lit.lit_kind == .float || expr.data.lit.lit_kind == .integer {
				lit := expr
				lit.data.lit.lit_type = prim
				code_ast.set_expr(expr_id, lit)
			}
		}
		.group {
			c.set_literal_type(code_ast, expr.data.group.left, prim)
		}
		.prefix {
			if expr.data.prefix.operator.kind == .dash || expr.data.prefix.operator.kind == .plus {
				c.set_literal_type(code_ast, expr.data.prefix.right, prim)
			}
		}
		else {}
	}
}

fn (c &Cat) make_int_literals_float(code_ast &ast.Ast, expr_id ast.ExprId) {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	match expr.kind {
		.basic_lit {
			if expr.data.lit.lit_kind == .integer {
				lit := expr
				lit.data.lit.lit_kind = .float
				code_ast.set_expr(expr_id, lit)
			}
		}
		.group {
			c.make_int_literals_float(code_ast, expr.data.group.left)
		}
		.prefix {
			if expr.data.prefix.operator.kind == .dash || expr.data.prefix.operator.kind == .plus {
				c.make_int_literals_float(code_ast, expr.data.prefix.right)
			}
		}
		.infix {
			k := expr.data.infix.operator.kind
			if k == .plus || k == .dash || k == .star || k == .slash || k == .mod {
				c.make_int_literals_float(code_ast, expr.data.infix.left)
				c.make_int_literals_float(code_ast, expr.data.infix.right)
			}
		}
		else {}
	}
}

fn (c &Cat) fit_call_arg_literals(code_ast &ast.Ast, expr ast.Expr) {
	fn_type := c.resolve_call_fn_type(code_ast, expr) or { return }
	key := expr.data.call.scope_id
	params := c.types_reg.get(fn_type).data.fnt.params
	for i, arg_id in expr.data.call.exprs {
		arg_idx := i
		if arg_idx >= params.len {
			break
		}
		param_type := c.facts.resolve_type(params[arg_idx].tid, key, ptr: false)
		c.fit_literals_to_target(code_ast, arg_id, param_type)
	}
}

fn (c &Cat) fit_init_field_literals(code_ast &ast.Ast, expr ast.Expr) {
	key := expr.data.struct_ini.origin_scope_id
	t := c.facts.find_type(expr.data.struct_ini.value, key)
	if t <= 0 {
		return
	}
	resolved := c.facts.resolve_type(t, key, ptr: false, alias: true)
	rec := c.types_reg.get(resolved)
	if rec.kind != .struct_type && rec.kind != .union_type {
		return
	}
	for _, kv in expr.data.struct_ini.kvs {
		key_expr := code_ast.expr(kv.key)
		if key_expr.kind != .ident {
			continue
		}
		field_ident := key_expr.data.ident.value
		if !c.type_rec_has_field(rec, field_ident) {
			continue
		}
		field_type := c.types_reg.field_type(resolved, field_ident)
		c.fit_literals_to_target(code_ast, kv.value, c.facts.resolve_type(field_type, key, ptr: false))
	}
}

// hint_literal_elem_types hints `target` element types to untyped array or map literal `expr_id`.
fn (c &Cat) hint_literal_elem_types(code_ast &ast.Ast, expr_id ast.ExprId, target types.TypeId, key string) {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	if expr.kind != .array_init && expr.kind != .map_init {
		return
	}
	resolved := c.facts.resolve_type(c.infer.resolve_type(target, key), key, ptr: false, alias: true)
	rec := c.types_reg.get(resolved)
	if rec.refs > 0 {
		return
	}
	literal := c.infer.infer_type_from_expr(code_ast, key, expr_id) or { return }
	if !c.untyped_literal_fits(literal, resolved, key) {
		return
	}
	if expr.kind == .array_init {
		elem_tid := expr.data.array_ini.tid
		if expr.data.array_ini.is_fixed || expr.data.array_ini.exprs.len == 0
			|| !(elem_tid <= 0 || c.types_reg.is_unknown(elem_tid)) || rec.kind != .array {
			return
		}
		elem := rec.data.wrap.value_type
		fitted := expr
		fitted.data.array_ini.tid = elem
		code_ast.set_expr(expr_id, fitted)
		for _, elem_id in expr.data.array_ini.exprs {
			c.hint_literal_elem_types(code_ast, elem_id, elem, key)
		}
		return
	}
	key_tid := expr.data.map_ini.key_tid
	if expr.data.map_ini.kvs.len == 0 || !(key_tid <= 0 || c.types_reg.is_unknown(key_tid)) || rec.kind != .map_type {
		return
	}
	fitted := expr
	fitted.data.map_ini.key_tid = rec.data.mp.key_type
	fitted.data.map_ini.value_tid = rec.data.mp.value_type
	code_ast.set_expr(expr_id, fitted)
	for _, kv in expr.data.map_ini.kvs {
		c.hint_literal_elem_types(code_ast, kv.key, rec.data.mp.key_type, key)
		c.hint_literal_elem_types(code_ast, kv.value, rec.data.mp.value_type, key)
	}
}

fn (c &Cat) untyped_literal_fits(literal types.TypeId, target types.TypeId, key string) bool {
	if c.types_reg.ident(c.types_reg.default_type(literal)) == c.types_reg.ident(literal) {
		return false
	}
	return c.untyped_fits(literal, target, key)
}

fn (c &Cat) untyped_fits(literal types.TypeId, target types.TypeId, key string) bool {
	exp := c.facts.resolve_type(c.infer.resolve_type(target, key), key, ptr: false, alias: true)
	lrec := c.types_reg.get(literal)
	if lrec.kind == .primitive && types.prim_is_untyped(lrec.data.prim.prim) {
		return c.types_reg.accepts_untyped(exp, lrec.data.prim.prim)
	}
	erec := c.types_reg.get(exp)
	if lrec.kind == .array && erec.kind == .array && erec.refs == 0 {
		return c.untyped_fits(lrec.data.wrap.value_type, erec.data.wrap.value_type, key)
	}
	if lrec.kind == .map_type && erec.kind == .map_type && erec.refs == 0 {
		keys_fit := c.untyped_fits(lrec.data.mp.key_type, erec.data.mp.key_type, key)
		values_fit := c.untyped_fits(lrec.data.mp.value_type, erec.data.mp.value_type, key)
		return keys_fit && values_fit
	}
	return c.types_reg.can_be_assigned_to(literal, exp)
}
