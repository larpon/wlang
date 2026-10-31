// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w
$import w.ast
$import w.token
$import w.types

// make_fixed_array_type builds a `FixedArray` type.
fn (p &Parser) make_fixed_array_type(size_expr ast.ExprId, value_type types.TypeId) types.TypeId {
	expr := p.code_ast.expr(size_expr)
	if expr.kind == .basic_lit && expr.data.lit.lit_kind == .integer {
		len := expr.data.lit.value.int()
		if len <= 0 {
			return p.error_type('fixed array size must be greater than zero, got `${expr.data.lit.value}`'@error,
				pos: expr.pos
			)
		}
		return p.types_reg.add_fixed_array(value_type, len, ast.c_nothing)
	}
	return p.types_reg.add_fixed_array(value_type, -1, size_expr)
}

pub fn (p &Parser) fn_type() !types.TypeId {
	// Prefix/NUD
	p.expect(.lpar) or {
		return error('(${@code.file}:${@code.line}) failed parsing function type: ${err.msg()}'@error)
	}
	parameters := []types.ParamRec{@allocator: p.types_reg.allocator}
	for p.cur_kind() != .rpar {
		// Detect `<ident> <type>`. <ident> is allowed for users to communicate intend. For example:
		// `alias Fn = fn (user_data &void, ptr &void)` which would otherwise be: `alias Fn = fn (&void, &void)`
		param_ident := ''
		if p.cur_kind() == .ident && p.peek_kind(1) in [4]token.Kind{.ident, .amp, .lsbr, .key_fn} {
			param_ident = p.cur().lexeme
			p.match(.ident)
		}

		tid := p.type()
		parameters << types.ParamRec{
			ident: param_ident
			tid:   tid
		}
		if p.match(.comma) {
			continue
		}
		break
	}

	rpar_line := p.cur().pos.line
	p.expect(.rpar) or {
		return error('(${@code.file}:${@code.line}) could not parse end of function type expression ${err.msg()}'@error)
	}

	return_type := p.types_reg.tid_void()
	if p.cur().pos.line != rpar_line {
		// no return type, the next line is e.g. the next struct field
	} else if p.cur_kind() == .not {
		p.next()
		inner := if p.cur_kind() in c_value_type_start_kinds || p.at_poly_param() {
			p.type()
		} else {
			p.types_reg.tid_void()
		}
		return_type = p.types_reg.add(types.TypeRec{
			kind: .result
			data: types.TypeData{wrap: types.WrapData{value_type: inner}}
		})
	} else if p.cur_kind() == .question {
		p.next()
		inner := if p.cur_kind() in c_value_type_start_kinds || p.at_poly_param() {
			p.type()
		} else {
			p.types_reg.tid_void()
		}
		return_type = p.types_reg.add(types.TypeRec{
			kind: .option
			data: types.TypeData{wrap: types.WrapData{value_type: inner}}
		})
	} else if p.cur_kind() in c_value_type_start_kinds || p.at_poly_param() {
		return_type = p.type()
	}

	return p.types_reg.add_fn(parameters, return_type, 0)
}

// thread_type parses `thread` / `thread <type>`.
fn (p &Parser) thread_type() types.TypeId {
	p.facts.code.has_spawn = true
	p.dotted_idents[w.c_async_module] = true // `thread` implicitly `$import` `async` module
	thread_tok := p.cur()
	p.next() // consume `thread`
	next := p.cur()
	has_value_type := next.pos.line == thread_tok.pos.line && (next.kind in c_value_type_start_kinds || p.at_poly_param())
	if has_value_type {
		poly_args := []types.TypeId{cap: 1, @allocator: p.types_reg.allocator}
		poly_args << p.type()
		return p.types_reg.add(types.TypeRec{
			kind: .deferred
			data: types.TypeData{
				type_name: types.TypeNameData{
					scope_id:  w.c_async_scope_id
					ident:     w.c_async_thread_ident
					poly_args: poly_args
				}
			}
		})
	}
	return p.types_reg.add_deferred(w.c_async_scope_id, w.c_async_void_thread_ident, 0)
}

// at_poly_param returns `true` when the parser is at a `$T` polymorphic type parameter
// (a `$` followed by a single uppercase ascii letter).
pub fn (p &Parser) at_poly_param() bool {
	if p.cur_kind() != .dollar || p.peek_kind(1) != .ident {
		return false
	}
	lex := p.peek(1).lexeme
	return int(lex.len) == 1 && lex.at(0) >= `A` && lex.at(0) <= `Z`
}

// parse_opt_poly_args parses an (optional) `.<T, ...>` polymorphic type argument list, allocated via `al`.
pub fn (p &Parser) parse_opt_poly_args(al mem.Allocator) []types.TypeId {
	if !(p.cur_kind() == .dot && p.peek_kind(1) == .lt) {
		return []types.TypeId{@allocator: al}
	}
	p.next() // consume `.`
	return p.parse_poly_arg_list(al)
}

// parse_poly_arg_list parses `< arg, ... >` polymorphic type arguments (from opening `<` in `.<`), allocated via `al`.
pub fn (p &Parser) parse_poly_arg_list(al mem.Allocator) []types.TypeId {
	p.next() // consume `<`
	args := []types.TypeId{cap: 2, @allocator: al}
	for !p.done() {
		cur := p.cur()
		// compile time value arg (`List.<4, int>`, `List.<size, int>`)
		is_value := cur.kind == .number || cur.kind in [3]token.Kind{.lpar, .dash, .bit_not} || (cur.kind == .ident && !w.is_type_ident(cur.lexeme) && types.prim_from_ident(cur.lexeme) == types.Prim.unknown && !p.is_import(cur.lexeme))
		if cur.kind == .number {
			p.next()
			args << p.types_reg.add(types.TypeRec{
				kind: .poly_value
				data: types.TypeData{poly: types.PolyValueData{value: cur.lexeme.int()}}
			})
		} else if is_value {
			e := p.expr(.lowest)
			args << p.types_reg.add(types.TypeRec{
				kind: .poly_value
				data: types.TypeData{poly: types.PolyValueData{expr: e}}
			})
		} else {
			args << p.type()
		}
		if p.match(.comma) {
			continue
		}
		break
	}
	p.expect_poly_arg_gt()
	return args
}

// expect_poly_arg_gt eats the closing `>` in a `.<...>` polymorphic type argument list
fn (p &Parser) expect_poly_arg_gt() {
	cur := p.cur()
	match cur.kind {
		.gt {
			p.next()
		}
		.right_shift {
			// split `>>` -> `>` (eaten) + `>`
			p.tokens[p.index] = token.make(.gt, '>', w.Pos{...cur.pos, index: cur.pos.index + 1})
		}
		.ge {
			// split `>=` -> `>` (eaten) + `=`
			p.tokens[p.index] = token.make(.assign, '=', w.Pos{...cur.pos, index: cur.pos.index + 1})
		}
		else {
			p.record_error('(${@code.file}:${@code.line}) expected ">" closing the `.<...>` type argument list, got "${cur.kind}"'@error,
				pos: cur.pos
			)
		}
	}
}

pub fn (p &Parser) type() types.TypeId {
	pos := p.cur().pos
	// If the type is a function
	if p.match(.key_fn) {
		return p.fn_type() or {
			return p.error_type('(${@code.file}:${@code.line}) ${err.msg()}'@error, pos: pos)
		}
	} else if p.match(.amp) {
		if p.cur_kind() == .ident && p.cur().lexeme == w.c_builtin_void_ident {
			p.next()
			return p.types_reg.ref_up(p.types_reg.tid_void())
		}
		inner := p.type()
		return p.types_reg.ref_up(inner)
	} else if p.match(.lsbr) {
		// `[]Type` -> dynamic array. `[<expr>]Type` -> fixed-size array.
		if p.match(.rsbr) {
			value_pos := p.cur().pos
			value_type := p.type()
			if !p.check_array_value_type(value_type, value_pos) {
				return p.types_reg.tid_unknown()
			}
			return p.types_reg.add_array(value_type)
		}
		size_expr := p.expr(.lowest)
		p.expect(.rsbr) or {
			return p.error_type('(${@code.file}:${@code.line}) expected "]" after length expression in fixed-size array type: ${err.msg()}'@error,
				pos: pos
			)
		}
		value_pos := p.cur().pos
		value_type := p.type()
		if !p.check_array_value_type(value_type, value_pos) {
			return p.types_reg.tid_unknown()
		}
		return p.make_fixed_array_type(size_expr, value_type)
	} else if p.match(.hash) {
		p.expect(.lsbr) or {
			return p.error_type('(${@code.file}:${@code.line}) expected "[" after "#" in map type: ${err.msg()}'@error,
				pos: pos
			)
		}
		key_type := p.type()
		p.expect(.rsbr) or {
			return p.error_type('(${@code.file}:${@code.line}) expected "]" after map key type: ${err.msg()}'@error,
				pos: pos
			)
		}
		value_type := p.type()
		return p.types_reg.add_map(key_type, value_type)
	} else if p.at_poly_param() {
		// `$T` polymorphic type parameter (always a single uppercase ascii letter)
		p.next() // consume `$`
		tp_tok := p.cur()
		p.next() // consume ident
		return p.types_reg.add_poly_param(tp_tok.lexeme)
	} else if p.cur_kind() == .key_chan {
		// `chan T` (`sync.Chan.<T>`)
		return p.chan_type()
	} else if p.cur_kind() == .ident && p.cur().lexeme == w.c_thread_type_ident {
		// `thread` / `thread T` type of `spawn`ed call
		return p.thread_type()
	}
	// Prefix/NUD
	type_ident := p.cur()
	if type_ident.kind == .ident && type_ident.lexeme == w.c_builtin_void_ident {
		// `error_type` advances past `void`
		return p.error_type('(${@code.file}:${@code.line}) `void` is only valid as `&void`'@error, pos: pos)
	}
	if p.match(.ident) || (w.is_complex_type_ident(type_ident.lexeme) && p.match(type_ident.kind)) {
		if type_ident.lexeme == w.c_builtin_string_ident {
			return p.types_reg.tid_string()
		} else if type_ident.lexeme == w.c_builtin_rune_ident {
			return p.types_reg.tid_rune()
		} else if p.is_type_ident(type_ident.lexeme) {
			// Parser does not resolve types: emit a Deferred that cat later fills in.
			return p.types_reg.add(types.TypeRec{
				kind: .deferred
				data: types.TypeData{
					type_name: types.TypeNameData{
						scope_id:  p.facts.cur_scope_id()
						ident:     type_ident.lexeme
						poly_args: p.parse_opt_poly_args(p.types_reg.allocator)
					}
				}
			})
		} else if p.is_import(type_ident.lexeme) && p.cur_kind() == .dot && p.peek_kind(1) == .ident
			&& p.is_type_ident(p.peek(1).lexeme) {
			// `<module>.<Type>`, e.g. `mem.Allocator`
			mod_alias := type_ident.lexeme
			p.dotted_idents[mod_alias] = true
			p.match(.dot)
			module_id := p.cur()
			p.match(.ident)
			ident := if p.mode == .fmt {
				p.facts.intern('${mod_alias}.${module_id.lexeme}'@(p.facts.allocator))
			} else {
				module_id.lexeme
			}
			return p.types_reg.add(types.TypeRec{
				kind: .deferred
				data: types.TypeData{
					type_name: types.TypeNameData{
						scope_id:          p.module_qualified_scope_id(mod_alias)
						ident:             ident
						poly_args:         p.parse_opt_poly_args(p.types_reg.allocator)
						has_module_prefix: true
					}
				}
			})
		} else if p.cur_kind() == .dot && p.peek_kind(1) == .ident && !p.is_import(type_ident.lexeme) {
			// `<module>.<Type>` where `<module>` is not `$import`ed...
			return p.error_type('(${@code.file}:${@code.line}) unknown module "${type_ident.lexeme}", did you `\$import ${type_ident.lexeme}`?'@error,
				pos: pos
			)
		}
		primitive_type := types.prim_from_ident(type_ident.lexeme)
		if primitive_type == .unknown {
			return p.error_type('(${@code.file}:${@code.line}) primitive type conversion of "${type_ident.lexeme}" failed.'@error,
				pos: pos
			)
		}
		return p.types_reg.add_primitive(primitive_type)
	}
	return p.error_type('(${@code.file}:${@code.line}) could not parse primitive type from "${p.cur_kind()}". Use, for example, `variable int` instead of just `variable`.'@error,
		pos: pos
	)
}

// check_array_value_type records an error if `value_type` is not a valid array element type
// (e.g. a multi-`&` reference like `&&Type`). Returns `true` when the type is acceptable.
pub fn (p &Parser) check_array_value_type(value_type types.TypeId, pos w.Pos) bool {
	if p.types_reg.refs(value_type) > 1 {
		p.record_error('(${@code.file}:${@code.line}) array element type cannot be a multi-level reference (`${p.types_reg.ident(value_type)}`), use a single `&` reference instead.'@error,
			pos: pos
		)
		return false
	}
	return true
}

fn (p &Parser) module_qualified_scope_id(mod_alias string) string {
	if p.mode == .fmt {
		return p.facts.intern('${w.c_global_ident}.${mod_alias}'@(p.facts.allocator))
	}
	return p.facts.intern('${p.facts.cur_scope_id()}${w.c_scope_qualifier}${mod_alias}'@(p.facts.allocator))
}
