// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module parser

import w
import w.ast
import w.types
import w.token

// make_fixed_array_type builds a `FixedArray` type.
fn (mut p Parser) make_fixed_array_type(size_expr ast.ExprId, value_type types.Type) types.Type {
	expr := p.ast.expr(size_expr)
	if expr is ast.BasicLitExpr && expr.kind == .integer {
		len := expr.value.int()
		if len <= 0 {
			return p.error_type('fixed array size must be greater than zero, got `${expr.value}`',
				pos: expr.pos
			)
		}
		return types.FixedArray{
			value_type: value_type
			len:        len
		}
	}
	return types.FixedArray{
		value_type: value_type
		len:        -1
		len_expr:   u32(size_expr)
	}
}

pub fn (mut p Parser) fn_type() !types.FnType {
	// Prefix/NUD
	p.expect(.lpar) or {
		return error('(${@FILE_LINE}) failed parsing function type: ${err.msg()}')
	}
	mut parameters := []types.Parameter{}
	for p.cur().kind != .rpar {
		// Detect `<ident> <type>`. <ident> is allowed for users to communicate intend. For example:
		// `alias Fn = fn (user_data &void, ptr &void)` which would otherwise be: `alias Fn = fn (&void, &void)`
		mut param_ident := ''
		if p.cur().kind == .ident && p.peek(1).kind in [.ident, .amp, .lsbr, .key_fn]! {
			param_ident = p.cur().lexeme
			p.match(.ident)
		}

		type := p.type()
		parameters << types.Parameter{
			ident: param_ident
			type:  type
		}
		if p.match(.comma) {
			continue
		}
		break
	}

	rpar_line := p.cur().pos().line
	p.expect(.rpar) or {
		return error('(${@FILE_LINE}) could not parse end of function type expression ${err.msg()}')
	}

	mut return_type := types.c_type_void
	if p.cur().pos().line != rpar_line {
		// no return type, the next line is e.g. the next struct field
	} else if p.cur().kind == .not {
		p.next()
		inner := if p.cur().kind in c_value_type_start_kinds || p.at_poly_param() {
			p.type()
		} else {
			types.c_type_void
		}
		return_type = types.Type(types.ResultType{
			value_type: inner
		})
	} else if p.cur().kind == .question {
		p.next()
		inner := if p.cur().kind in c_value_type_start_kinds || p.at_poly_param() {
			p.type()
		} else {
			types.c_type_void
		}
		return_type = types.Type(types.OptionType{
			value_type: inner
		})
	} else if p.cur().kind in c_value_type_start_kinds || p.at_poly_param() {
		return_type = p.type()
	}

	return types.FnType{
		params:      parameters
		return_type: types.opt_type(return_type)
	}
}

pub fn (mut p Parser) type() types.Type {
	pos := p.cur().pos()
	// If the type is a function
	if p.match(.key_fn) {
		return p.fn_type() or { return p.error_type('(${@FILE_LINE}) ${err.msg()}', pos: pos) }
	} else if p.match(.amp) {
		if p.cur().kind == .ident && p.cur().lexeme == w.c_builtin_void_ident {
			p.next()
			return types.c_type_void.with_refs(1)
		}
		inner := p.type()
		return inner.with_refs(inner.refs() + 1)
	} else if p.match(.lsbr) {
		// `[]Type` -> dynamic array. `[<expr>]Type` -> fixed-size array.
		if p.match(.rsbr) {
			value_pos := p.cur().pos()
			value_type := p.type()
			if err := p.check_array_value_type(value_type, value_pos) {
				return err
			}
			return types.Array{
				value_type: value_type
			}
		}
		size_expr := p.expr(.lowest)
		p.expect(.rsbr) or {
			return p.error_type('(${@FILE_LINE}) expected "]" after length expression in fixed-size array type: ${err.msg()}',
				pos: pos
			)
		}
		value_pos := p.cur().pos()
		value_type := p.type()
		if err := p.check_array_value_type(value_type, value_pos) {
			return err
		}
		return p.make_fixed_array_type(size_expr, value_type)
	} else if p.match(.hash) {
		p.expect(.lsbr) or {
			return p.error_type('(${@FILE_LINE}) expected "[" after "#" in map type: ${err.msg()}',
				pos: pos
			)
		}
		key_type := p.type()
		p.expect(.rsbr) or {
			return p.error_type('(${@FILE_LINE}) expected "]" after map key type: ${err.msg()}',
				pos: pos
			)
		}
		value_type := p.type()
		return types.Map{
			key_type:   key_type
			value_type: value_type
		}
	} else if p.at_poly_param() {
		// `$T` polymorphic type parameter (always a single uppercase ascii letter)
		p.next() // consume `$`
		tp_tok := p.cur()
		p.next() // consume ident
		return types.PolyParam{
			ident: tp_tok.lexeme
		}
	} else if p.cur().kind == .key_chan {
		// `chan T` (`sync.Chan.<T>`)
		return p.chan_type()
	} else if p.cur().kind == .ident && p.cur().lexeme == w.c_thread_type_ident {
		// `thread` / `thread T` type of `spawn`ed call
		return p.thread_type()
	}
	mut primitive_type := w.Type.unknown
	// Prefix/NUD
	type_ident := p.cur()
	if type_ident.kind == .ident && type_ident.lexeme == w.c_builtin_void_ident {
		// `error_type` advances past `void`
		return p.error_type('(${@FILE_LINE}) `void` is only valid as `&void`', pos: pos)
	}
	if p.match(.ident) || (w.is_complex_type_ident(type_ident.lexeme) && p.match(type_ident.kind)) {
		if type_ident.lexeme == w.c_builtin_string_ident {
			return types.c_type_string
		} else if type_ident.lexeme == w.c_builtin_rune_ident {
			return types.c_type_rune
		} else if w.is_type_ident(type_ident.lexeme) {
			// Parser does not resolve types: emit a Deferred that cat later fills in.
			return types.Deferred{
				scope_id:  p.facts.cur_scope_id()
				ident:     type_ident.lexeme
				poly_args: p.parse_opt_poly_args()
			}
		} else if type_ident.lexeme in p.facts.all_imports && p.cur().kind == .dot
			&& p.peek(1).kind == .ident && w.is_type_ident(p.peek(1).lexeme) {
			// `<module>.<Type>`, e.g. `mem.Allocator`
			mod_alias := type_ident.lexeme
			p.dotted_idents[mod_alias] = true
			p.match(.dot)
			module_id := p.cur()
			p.match(.ident)

			ident := if p.mode == .fmt {
				'${mod_alias}.${module_id.lexeme}'
			} else {
				module_id.lexeme
			}
			return types.Deferred{
				scope_id:          p.module_qualified_scope_id(mod_alias)
				ident:             ident
				poly_args:         p.parse_opt_poly_args()
				has_module_prefix: true
			}
		} else if _ := p.foreign_type_lib(p.facts.cur_scope_id(), type_ident.lexeme) {
			// `@[foreign: <lib>]` to accept C type names (with e.g. lowercase)
			return types.Deferred{
				scope_id: p.facts.cur_scope_id()
				ident:    type_ident.lexeme
			}
		} else if p.cur().kind == .dot && p.peek(1).kind == .ident
			&& type_ident.lexeme !in p.facts.all_imports {
			// `<module>.<Type>` where `<module>` is not `$import`ed...
			return p.error_type('(${@FILE_LINE}) unknown module "${type_ident.lexeme}", did you `\$import ${type_ident.lexeme}`?',
				pos: pos
			)
		} else {
			primitive_type = w.typed_primitive_from(type_ident.lexeme) or {
				return p.error_type('(${@FILE_LINE}) primitive type conversion of "${type_ident.lexeme}" failed.',
					pos: pos
				)
			}
		}
	} else {
		return p.error_type('(${@FILE_LINE}) could not parse primitive type from "${p.cur().kind}". Use, for example, `variable int` instead of just `variable`.',
			pos: pos
		)
	}

	assert primitive_type in w.c_typed_primitives
	return types.Primitive{
		type: primitive_type
		// TODO: size
	}
}

// thread_type parses `thread` / `thread <type>`.
fn (mut p Parser) thread_type() types.Type {
	thread_tok := p.cur()
	p.next() // consume `thread`
	p.facts.code.has_spawn = true
	p.dotted_idents[w.c_async_module] = true // `thread` implicitly `$import` `async` module
	next := p.cur()
	has_value_type := next.pos().line == thread_tok.pos().line
		&& (next.kind in c_value_type_start_kinds || p.at_poly_param())
	if has_value_type {
		return types.Deferred{
			scope_id:  w.c_async_scope_id
			ident:     w.c_async_thread_ident
			poly_args: [p.type()]
		}
	}
	return types.Deferred{
		scope_id: w.c_async_scope_id
		ident:    w.c_async_void_thread_ident
	}
}

// at_poly_param returns `true` when the parser is at a `$T` polymorphic type parameter
// (a `$` followed by a single uppercase ascii letter).
pub fn (mut p Parser) at_poly_param() bool {
	if p.cur().kind != .dollar || p.peek(1).kind != .ident {
		return false
	}
	lex := p.peek(1).lexeme
	return lex.len == 1 && lex[0].is_capital()
}

// parse_opt_poly_args parses an (optional) `.<T, ...>` polymorphic type argument list
pub fn (mut p Parser) parse_opt_poly_args() []types.Type {
	if !(p.cur().kind == .dot && p.peek(1).kind == .lt) {
		return []
	}
	p.next() // consume `.`
	return p.parse_poly_arg_list()
}

// parse_poly_arg_list parses `< arg, ... >` polymorphic type arguments (from opening `<` in `.<`)
pub fn (mut p Parser) parse_poly_arg_list() []types.Type {
	p.next() // consume `<`
	mut args := []types.Type{}
	for !p.done() {
		cur := p.cur()
		// compile time value arg (`List.<4, int>`, `List.<size, int>`)
		is_value := cur.kind == .number || cur.kind in [.lpar, .dash, .bit_not]!
			|| (cur.kind == .ident && !w.is_type_ident(cur.lexeme)
			&& !w.is_primitive_type_ident(cur.lexeme) && cur.lexeme !in p.facts.all_imports)
		if cur.kind == .number {
			p.next()
			args << types.PolyValue{
				value: cur.lexeme.int()
			}
		} else if is_value {
			e := p.expr(.lowest)
			args << types.PolyValue{
				expr: u32(e)
			}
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
fn (mut p Parser) expect_poly_arg_gt() {
	cur := p.cur()
	match cur.kind {
		.gt {
			p.next()
		}
		.right_shift {
			// split `>>` -> `>` (eaten) + `>`
			p.tokens[p.index] = token.make(.gt, '>', w.Pos{ ...cur.pos(), index: cur.pos().index + 1 })
		}
		.ge {
			// split `>=` -> `>` (eaten) + `=`
			p.tokens[p.index] = token.make(.assign, '=', w.Pos{
				...cur.pos()
				index: cur.pos().index + 1
			})
		}
		else {
			p.error('(${@FILE_LINE}) expected ">" closing the `.<...>` type argument list, got "${cur.kind}"',
				pos: cur.pos()
			)
		}
	}
}

// check_array_value_type returns a `types.Err` if `value_type` is not a valid array element type
// (e.g. a multi-`&` reference like `&&Type`). Returns `none` when the type is acceptable.
pub fn (mut p Parser) check_array_value_type(value_type types.Type, pos w.Pos) ?types.Err {
	if value_type.refs() > 1 {
		return p.error_type('(${@FILE_LINE}) array element type cannot be a multi-level reference (`${value_type.ident()}`), use a single `&` reference instead.',
			pos: pos
		)
	}
	return none
}

fn (mut p Parser) module_qualified_scope_id(alias string) string {
	if p.mode == .fmt {
		return '${w.c_global_ident}.${alias}'
	}
	return '${p.facts.cur_scope_id()}${w.c_scope_qualifier}${alias}'
}
