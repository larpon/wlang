// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.types
import w.facts { ScopeKey }

@[params]
pub struct FixedArraySizesConfig {
pub:
	types_only bool // `true` = resolve *declared* types only (e.g. omit array literals)
}

// resolve_fixed_array_sizes walks `code_ast` and replaces every `types.FixedArray.len_expr` with a known `len`.
// NOTE: also rewrites `Alias{}` literals into `[<length expr>]<Type>{}` if alias is for an FixedArray.
// Compliant with some of https://www.doc.ic.ac.uk/~susan/475/unmain.html :D
pub fn (mut c Cat) resolve_fixed_array_sizes(mut code_ast ast.AST, config FixedArraySizesConfig) {
	key := ScopeKey.from_id(code_ast.scope_id)
	for i in 1 .. code_ast.exprs.len {
		mut expr := code_ast.exprs[i]
		// NOTE: rewriting of `Alias{}` (where `Alias` targets a `FixedArray`) is done in `rewrite_array_alias_init`
		if mut expr is ast.ArrayInitExpr {
			expr.type = c.resolve_fixed_array_sizes_in_type(code_ast, expr.type, key)
			if expr.is_fixed && !config.types_only {
				fa := expr.type as types.FixedArray
				if fa.len >= 0 && expr.exprs.len > fa.len {
					code_ast.errors << w.make_error(.cat, 'fixed-size array initializer has ${expr.exprs.len} values but type `${fa.ident()}` expects at most ${fa.len}',
						pos: expr.pos
					)
				}
				// NOTE: Cat pad (please keep comments in sync):
				// pad values so bytecode compiler `fixed_array_init_expr` can emit in proper order
				if fa.len > 0 && expr.exprs.len < fa.len && expr.init == ast.c_nothing {
					elem_type := c.facts.resolve_type(fa.value_type, key,
						ptr:   false
						alias: true
					)
					for _ in expr.exprs.len .. fa.len {
						pad_id := ast.type_default_value_expr(mut code_ast, elem_type,
							key.id())
						c.stats_add_desugar_node(&code_ast, pad_id)
						expr.exprs << pad_id
					}
				}
			}
			code_ast.exprs[i] = ast.Expr(expr)
		} else if mut expr is ast.FnExpr {
			mut params := expr.params.clone()
			mut params_changed := false
			for j, p in params {
				rt := c.resolve_fixed_array_sizes_in_type(code_ast, p.type, key)
				if rt.ident() != p.type.ident() {
					params[j].type = rt
					params_changed = true
				}
			}
			mut new_return := expr.return_type
			mut rt_changed := false
			if rt := expr.return_type {
				rr := c.resolve_fixed_array_sizes_in_type(code_ast, rt, key)
				if rr.ident() != rt.ident() {
					new_return = ?types.Type(rr)
					rt_changed = true
				}
			}
			if params_changed || rt_changed {
				expr.params = params
				expr.return_type = new_return
				code_ast.exprs[i] = ast.Expr(expr)
			}
		} else if mut expr is ast.CastExpr {
			resolved := c.resolve_fixed_array_sizes_in_type(code_ast, expr.type, key)
			if resolved.ident() != expr.type.ident() {
				expr.type = resolved
				code_ast.exprs[i] = ast.Expr(expr)
			}
		}
	}
	for i in 1 .. code_ast.stmts.len {
		mut stmt := code_ast.stmts[i]
		if mut stmt is ast.DeclStmt {
			if !stmt.type_hint.is_unknown() {
				resolved := c.resolve_fixed_array_sizes_in_type(code_ast, stmt.type_hint,
					key)
				if resolved.ident() != stmt.type_hint.ident() {
					stmt.type_hint = resolved
					code_ast.stmts[i] = ast.Stmt(stmt)
				}
			}
			// TODO: this could probably be done much smarter?:
			// Force `x :[<length expr>]<Type>: [...]` so the value has the FixedArray type for stages after this
			// Also handles `x :Alias: [...]` where `Alias` resolves to a `FixedArray`
			if stmt.value != ast.c_nothing && !config.types_only {
				mut fa_hint := ?types.FixedArray(none)
				if stmt.type_hint is types.FixedArray {
					fa_hint = stmt.type_hint as types.FixedArray
				} else if !stmt.type_hint.is_unknown() {
					resolved := c.facts.resolve_type(c.resolve_type(stmt.type_hint, key),
						key,
						ptr:   false
						alias: true
					)
					if resolved is types.FixedArray {
						fa_hint = resolved
					}
				}
				if fa := fa_hint {
					value_expr := code_ast.expr(stmt.value)
					if value_expr is ast.ArrayInitExpr && !value_expr.is_fixed {
						// Dynamic array *literal* becomes a fixed array so we decrement here
						c.facts.stats.desugar.array_init_expr--
						mut adjusted_value_expr := value_expr
						adjusted_value_expr.type = types.Type(fa)
						adjusted_value_expr.is_fixed = true
						adjusted_value_expr.len = code_ast.make_expr(ast.BasicLitExpr{
							pos:   value_expr.pos
							kind:  .integer
							value: '${fa.len}'
						})
						code_ast.set_expr(stmt.value, adjusted_value_expr)
					}
				}
			}
		} else if mut stmt is ast.UnionOrStructDeclStmt {
			mut fields := stmt.fields.clone()
			mut changed := false
			for j, f in fields {
				rf := c.resolve_fixed_array_sizes_in_type(code_ast, f.type, key)
				if rf.ident() != f.type.ident() {
					fields[j].type = rf
					changed = true
				}
			}
			if changed {
				stmt.fields = fields
				code_ast.stmts[i] = ast.Stmt(stmt)
			}
		} else if mut stmt is ast.AliasDeclStmt {
			resolved := c.resolve_fixed_array_sizes_in_type(code_ast, stmt.target_type,
				key)
			if resolved.ident() != stmt.target_type.ident() {
				stmt.target_type = resolved
				code_ast.stmts[i] = ast.Stmt(stmt)
			}
		}
	}
}

// resolve_fixed_array_sizes_in_type recursively resolves any unresolved `FixedArray.len` in `t`.
fn (c &Cat) resolve_fixed_array_sizes_in_type(code_ast &ast.AST, t types.Type, key ScopeKey) types.Type {
	return match t {
		types.FixedArray {
			value_type := c.resolve_fixed_array_sizes_in_type(code_ast, t.value_type,
				key)
			mut len := t.len
			if len < 0 && t.len_expr != 0 {
				if v := c.eval_const_int(code_ast, ast.ExprId(t.len_expr), key) {
					len = int(v)
				}
			}
			types.Type(types.FixedArray{
				value_type: value_type
				len:        len
				len_expr:   t.len_expr
				refs:       t.refs
			})
		}
		types.Array {
			types.Type(types.Array{
				value_type: c.resolve_fixed_array_sizes_in_type(code_ast, t.value_type,
					key)
				refs:       t.refs
			})
		}
		types.Alias {
			types.Type(types.Alias{
				ident:       t.ident
				target_type: c.resolve_fixed_array_sizes_in_type(code_ast, t.target_type,
					key)
				refs:        t.refs
			})
		}
		types.Deferred {
			lookup_key := if t.scope_id != '' { ScopeKey.from_id(t.scope_id) } else { key }
			type_opt, _ := c.facts.find_type(t.ident, lookup_key)
			if r := type_opt {
				r.with_refs(r.refs() + t.refs)
			} else {
				t
			}
		}
		else {
			t
		}
	}
}

// resolve_fixed_array_lens_in_type recursively resolves any unresolved `FixedArray.len` in `t` while leaving every `Deferred` type intact.
fn (c &Cat) resolve_fixed_array_lens_in_type(code_ast &ast.AST, t types.Type, key ScopeKey) types.Type {
	return match t {
		types.FixedArray {
			value_type := c.resolve_fixed_array_lens_in_type(code_ast, t.value_type, key)
			mut len := t.len
			if len < 0 && t.len_expr != 0 {
				if v := c.eval_const_int(code_ast, ast.ExprId(t.len_expr), key) {
					len = int(v)
				}
			}
			types.Type(types.FixedArray{
				value_type: value_type
				len:        len
				len_expr:   t.len_expr
				refs:       t.refs
			})
		}
		types.Array {
			types.Type(types.Array{
				value_type: c.resolve_fixed_array_lens_in_type(code_ast, t.value_type,
					key)
				refs:       t.refs
			})
		}
		types.Alias {
			types.Type(types.Alias{
				ident:       t.ident
				target_type: c.resolve_fixed_array_lens_in_type(code_ast, t.target_type,
					key)
				refs:        t.refs
			})
		}
		else {
			t
		}
	}
}

// check_fixed_array_index_bounds reports a CAT error for constant out-of-bounds access.
pub fn (c &Cat) check_fixed_array_index_bounds(mut code_ast ast.AST, expr ast.IndexExpr) {
	left_expr := code_ast.expr(expr.left)
	key := if left_expr is ast.IdentExpr {
		ScopeKey.from_id(left_expr.scope_id)
	} else {
		ScopeKey.from_id(code_ast.scope_id)
	}
	left_type := c.infer_type_from_expr(code_ast, key, left_expr) or { return }
	resolved := c.facts.resolve_type(left_type, key, ptr: false, alias: true)
	fa := if resolved is types.FixedArray {
		resolved
	} else if resolved.is_ref() {
		inner := resolved.with_refs(0)
		if inner is types.FixedArray {
			inner
		} else {
			return
		}
	} else {
		return
	}
	if fa.len < 0 {
		return
	}
	idx := c.eval_const_int(code_ast, expr.index, key) or { return }
	if idx < 0 || idx >= fa.len {
		code_ast.errors << w.make_error(.cat, 'fixed-size array index ${idx} out of bounds for `${fa.ident()}`',
			pos: expr.pos
		)
	}
}

// eval_const_int evaluates a compile-time integer-valued expression in `code_ast`.
fn (c &Cat) eval_const_int(code_ast &ast.AST, expr_id ast.ExprId, key ScopeKey) ?i64 {
	if expr_id == ast.c_nothing {
		return none
	}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.BasicLitExpr {
			if expr.kind == .integer {
				return expr.value.i64()
			}
		}
		ast.IdentExpr {
			for sid in code_ast.body {
				s := code_ast.stmt(sid)
				if s is ast.DeclStmt && s.ident == expr.value && s.value != ast.c_nothing {
					return c.eval_const_int(code_ast, s.value, key)
				}
			}
		}
		ast.InfixExpr {
			l := c.eval_const_int(code_ast, expr.left, key) or { return none }
			r := c.eval_const_int(code_ast, expr.right, key) or { return none }
			return match expr.operator.kind {
				.plus {
					?i64(l + r)
				}
				.dash {
					?i64(l - r)
				}
				.star {
					?i64(l * r)
				}
				.slash {
					if r == 0 {
						none
					} else {
						?i64(l / r)
					}
				}
				.mod {
					if r == 0 {
						none
					} else {
						?i64(l % r)
					}
				}
				else {
					none
				}
			}
		}
		ast.PrefixExpr {
			r := c.eval_const_int(code_ast, expr.right, key) or { return none }
			return match expr.operator.kind {
				.dash { ?i64(-r) }
				.bit_not { ?i64(~r) }
				else { none }
			}
		}
		ast.GroupExpr {
			return c.eval_const_int(code_ast, expr.expr, key)
		}
		else {}
	}
	return none
}
