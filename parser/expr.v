// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module parser

import w
import w.ast
import w.facts as _ { Scope, ScopeKey }
import w.token
import w.types

pub fn number_expr(prefix string, tok token.Token) ast.Expr {
	$if trace_parser ? {
		// $if trace_parser ? {
		// 	p.trace('>', @FN)
		// 	defer(fn) { p.trace('<', @FN) }
		// }
		eprintln('> ${@FN} prefix: "${prefix}"')
		defer(fn) { eprintln('< ${@FN} prefix: "${prefix}"') }
	}
	lit := tok.lexeme

	kind := if lit.index_any('.eE') >= 0 && lit[..2] !in ['0x', '0X', '0o', '0O', '0b', '0B'] {
		ast.BasicLitKind.float
	} else {
		ast.BasicLitKind.integer
	}
	return ast.BasicLitExpr{
		pos:   tok.pos()
		kind:  kind
		value: prefix + lit
	}
}

pub fn primary_expr(mut p Parser) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok := p.cur()
	defer { p.next() }
	match tok.kind {
		.number {
			return p.ast.make_expr(number_expr('', tok))
		}
		.string {
			return p.string_expr()
		}
		.rune {
			return p.ast.make_expr(ast.BasicLitExpr{
				pos:   tok.pos()
				kind:  .rune
				value: tok.lexeme.all_after('`').all_before_last('`')
			})
		}
		.ident {
			return p.ident_expr()
		}
		.key_nil {
			return p.ast.make_expr(ast.NilExpr{
				pos: tok.pos()
			})
		}
		.key_true {
			return p.ast.make_expr(ast.BasicLitExpr{
				pos:   tok.pos()
				kind:  .bool
				value: 'true'
			})
		}
		.key_false {
			return p.ast.make_expr(ast.BasicLitExpr{
				pos:   tok.pos()
				kind:  .bool
				value: 'false'
			})
		}
		.lsbr {
			return p.array_init_expr()
		}
		.hash {
			return p.map_init_expr()
		}
		else {
			return p.error_expr('(${@FILE_LINE}) no match for primary expression for Kind.${tok.kind} (${tok.lexeme}).',
				pos: tok.pos()
			)
		}
	}
}

pub fn (mut p Parser) expr(bp token.Precedence) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}
	if p.skip() {
		return p.ast.make_expr(ast.error_expr('(${@FILE_LINE}) skip in ${@FN}'))
	}

	mut tok := p.cur()

	// Set some state to better be able to guide to map declaration
	if p.prev().kind == .lcbr || tok.kind == .lcbr {
		p.state.is_inside_scope = true
	} else if p.prev().kind == .rcbr || tok.kind == .rcbr {
		p.state.is_inside_scope = false
	}

	prefix_fn := p.prefix_lu[tok.kind] or {
		if p.state.is_inside_scope && p.match(.colon) {
			return p.error_expr('(${@FILE_LINE}) use `#{...}` or `#[Type]Type{}` to declare maps',
				pos: tok.pos()
			)
		}

		return p.error_expr('(${@FILE_LINE}) no (Prefix/NUD) lookup for Kind.${tok.kind} (${tok.lexeme})',
			pos: tok.pos()
		)
	}

	mut left := prefix_fn(mut p)
	tok = p.cur()

	for tok.kind != .eof && int(bp) < int(tok.precedence()) {
		infix_fn := p.infix_lu[tok.kind] or { return left }
		left = infix_fn(mut p, left)
		tok = p.cur()
	}

	return left
}

pub fn (mut p Parser) grouping() ast.ExprId {
	return grouping_expr(mut p)
}

// grouping_expr (Prefix/NUD) parses code like `(<expr>)`.
pub fn grouping_expr(mut p Parser) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	start_pos := p.cur().pos()
	p.expect(.lpar) or {
		return p.error_expr('(${@FILE_LINE}) could not parse start in group expression: ${err.msg()}',
			pos: start_pos
		)
	}
	expr := p.expr(.lowest)
	p.expect(.rpar) or {
		return p.error_expr('(${@FILE_LINE}) could not parse end in group expression: ${err.msg()}',
			pos: start_pos
		)
	}
	return p.ast.make_expr(ast.GroupExpr{
		pos:  start_pos
		expr: expr
	})
}

// context_expr (Prefix/NUD) parses the `context` keyword as an expression.
pub fn context_expr(mut p Parser) ast.ExprId {
	start_pos := p.cur().pos()
	p.expect(.key_context) or {
		return p.error_expr('(${@FILE_LINE}) could not parse context expression: ${err.msg()}',
			pos: start_pos
		)
	}
	p.facts.code.has_context = true
	return p.ast.make_expr(ast.ContextExpr{
		pos: start_pos
	})
}

// enum_value_expr (Prefix/NUD) parses `.<ident>` as an enum field shorthand.
pub fn enum_value_expr(mut p Parser) ast.ExprId {
	start_pos := p.cur().pos()
	p.expect(.dot) or {
		return p.error_expr('(${@FILE_LINE}) could not parse enum value expression: ${err.msg()}',
			pos: start_pos
		)
	}
	if !p.match(.ident) {
		return p.error_expr('(${@FILE_LINE}) expected identifier after "." in enum value expression',
			pos: p.cur().pos()
		)
	}
	field_ident := p.peek(-1).lexeme
	return p.ast.make_expr(ast.EnumValueExpr{
		pos:      start_pos
		ident:    field_ident
		scope_id: p.facts.cur_scope_id()
	})
}

// comptime_const_expr parses `@<namespace>.<ident>` (e.g., `@os.linux`, `@arch.amd64`, `@code.line`).
pub fn comptime_const_expr(mut p Parser) ast.ExprId {
	start_pos := p.cur().pos()
	p.expect(.at) or {
		return p.error_expr('(${@FILE_LINE}) could not parse builtin constant: ${err.msg()}',
			pos: start_pos
		)
	}
	ns_tok := p.cur()
	p.expect(.ident) or {
		return p.error_expr('expected namespace after `@` (e.g., `@os`, `@arch`, `@code`)',
			pos: start_pos
		)
	}
	namespace := ns_tok.lexeme

	p.expect(.dot) or {
		return p.error_expr('expected `.` after `@${namespace}`',
			pos: p.cur().pos()
		)
	}

	ident_tok := p.cur()
	p.expect(.ident) or {
		return p.error_expr('expected identifier after `@${namespace}.`',
			pos: p.cur().pos()
		)
	}
	ident := ident_tok.lexeme

	if p.mode == .normal {
		p.facts.stats.comptime.const_expr++
	}

	return p.ast.make_expr(ast.CompTimeConstExpr{
		pos:       start_pos.extend(ident_tok.pos())
		namespace: namespace
		ident:     ident
	})
}

pub fn (mut p Parser) ident_expr() ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}

	if !p.check(.ident) {
		return p.error_expr('(${@FILE_LINE}) expected ident but got "${p.cur().kind}',
			pos: p.cur().pos()
		)
	}

	tok := p.cur()
	// start_pos := tok.pos()

	ident := tok.lexeme

	// c'...' C string literal
	if ident == 'c' && p.peek(1).kind == .string {
		p.next() // consume the `c` ident, advance to the string token
		return p.cstring_expr()
	}

	if w.is_primitive_type_ident(ident) && p.peek(1).kind == .lpar {
		// Parse primitive type casts like `x :: u32(y)`
		return p.cast_expr()
	}

	if p.mode == .normal {
		if p.state.depth == 0 {
			var_obj, _ := p.facts.find_var(ident, p.facts.key)
			if var_obj != none {
				var_type := var_obj.type
				if var_type !is types.Primitive {
				} else {
					fqi := p.facts.key.top_level_id()
					depqi := '${p.facts.cur_scope_id()}.${ident}'
					p.facts.solver.add_once(fqi, [depqi])
				}
			}
		} else {
			var_obj, var_scope := p.facts.find_var(ident, p.facts.key, var_refs: false)
			if var_obj != none {
				var_type := var_obj.type
				if var_type is types.TRef {
					fqi := p.facts.key.top_level_id()
					depqi := '${var_type.scope_id}.${var_type.ident}'
					p.facts.solver.add_once(fqi, [depqi])
				} else if var_type is types.Pointer {
					// Pointer types have no symbol table entry of their own.
					// If the inner type is a TRef (e.g. &SomeStruct), track the dependency on that named type.
					inner := var_type.type
					if inner is types.TRef {
						fqi := var_scope.name
						depqi := '${inner.scope_id}.${inner.ident}'
						p.facts.solver.add_once(fqi, [depqi])
					}
					// For &void, &int, etc.: inner type is built-in, no dependency to track.
				} else if var_type !is types.Primitive {
					// dump(var_type)
					// dump(ident)
					_, type_scope := p.facts.find_type_or_error(var_type.ident(), p.facts.key) or {
						$if todo ? {
							eprintln('TODO: (${@FILE_LINE}) could not get type of ident "${var_type.ident()}", that is a sign of incomplete type parsing: ${err.msg()}')
						}
						unsafe {
							goto todo_goto
						}
						// BUG:
						return p.ast.make_expr(ast.error_expr('TODO: (${@FILE_LINE}) could not get type of ident "${var_type.ident()}", that is a sign of incomplete type parsing: ${err.msg()}'))
					}
					fqi := var_scope.name
					depqi := '${type_scope.name}.${var_type.ident()}'
					p.facts.solver.add_once(fqi, [depqi])
				}
				// TODO: is this ever needed?
				//     else if var_scope.name == p.facts.key.module_id() {
				// 	fqi := p.facts.key.top_level_id()
				// 	depqi := '${var_scope.name}.${ident}'
				// 	p.facts.solver.add_once(fqi, [depqi])
				// }
			} else {
				mut ident_type := types.Type{}
				mut type_scope := &Scope(unsafe { nil })
				ident_type, type_scope = p.facts.find_type_or_error(ident, p.facts.key) or {
					$if todo ? {
						if ident !in p.facts.stats.all_imports {
							// TODO: make this a panic and run `v test .` to see what is missing
							eprintln('TODO: (${@FILE_LINE}) could not get type of ident "${ident}", that is a sign of incomplete type parsing: ${err.msg()}.')
						} else {
							eprintln('TODO: (${@FILE_LINE}) type of ident "${ident}", is a module')
						}
					}
					unsafe {
						goto todo_goto
					}
					// BUG:
					return p.ast.make_expr(ast.error_expr('TODO: (${@FILE_LINE}) could not get type of ident "${ident}", that is a sign of incomplete type parsing: ${err.msg()}.
This is probably OK if it is something guarded by compile time logic like:
* if "${ident}" is a module
* if "${ident}" is not yet loaded via a `\$load \'...\'` statement'))
					// }
				}
				fqi := p.facts.key.top_level_id()
				mut depqi := '${type_scope.name}.${ident_type.ident()}'
				if ident_type is types.FnType {
					depqi = '${type_scope.name}.${ident}'
				}
				if fqi == depqi {
					// self-reference, recursive fn or type used within its own scope
					unsafe {
						goto todo_goto
					}
				}
				p.facts.solver.add_once(fqi, [depqi])
			}
		}
	}

	todo_goto:
	ident_expr := ast.IdentExpr{
		pos:      tok.pos()
		value:    ident
		scope_id: p.facts.cur_scope_id()
	}

	if w.is_type_ident(ident) {
		next_kind := p.peek(1).kind
		// A type ident followed by `(` is a function call e.g. C FFI functions defined via `$foreign`.
		// TODO: make sure we check/error that W functions can not be declared with PascalCase, camelCase, kebab-case etc.
		if next_kind == .lpar {
			return p.ast.make_expr(ident_expr)
		}
		// A type ident followed by `.` could be an enum field access (e.g. `Type.circle`).
		// Check if the type is an enum and return a plain IdentExpr so the infix `.` handler
		// creates a MemberExpr.
		if next_kind == .dot {
			type_opt, _ := p.facts.find_type(ident, p.facts.key)
			if type_obj := type_opt {
				if type_obj is types.Enum {
					return p.ast.make_expr(ident_expr)
				}
			}
		}
		return p.union_or_struct_init_expr()
	}
	return p.ast.make_expr(ident_expr)
}

// cast_expr parses `<Type>(<expr>)` (e.g. `i16(x)`, `&void(s)`).
pub fn (mut p Parser) cast_expr() ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	type_tok := p.cur()
	start_pos := type_tok.pos()
	target_type := p.type()
	p.expect(.lpar) or {
		return p.error_expr('(${@FILE_LINE}) expected "(" after type "${type_tok.lexeme}" in cast expression: ${err.msg()}',
			pos: p.cur().pos()
		)
	}
	inner := p.expr(.lowest)
	if !p.check(.rpar) {
		return p.error_expr('(${@FILE_LINE}) expected ")" as end of cast expression, got "${p.cur().kind}"',
			pos: start_pos.extend(p.cur().pos())
		)
	}
	return p.ast.make_expr(ast.CastExpr{
		pos:  start_pos.extend(p.cur().pos())
		type: target_type
		expr: inner
	})
}

pub fn (mut p Parser) string_expr() ast.ExprId {
	tok := p.cur()
	mut delim := ''
	if dlm := tok.lexeme[0] {
		delim = dlm.ascii_str()
	}
	return p.ast.make_expr(ast.BasicLitExpr{
		pos:   tok.pos()
		kind:  .string
		delim: delim
		value: parse_string_expr_value(tok.lexeme)
		hints: .const | .compile_time_const // TODO: in current phase all string expr are const (no interpolation)
	})
}

pub fn (mut p Parser) cstring_expr() ast.ExprId {
	tok := p.cur()
	mut delim := ''
	if dlm := tok.lexeme[0] {
		delim = dlm.ascii_str()
	}
	return p.ast.make_expr(ast.BasicLitExpr{
		pos:   tok.pos()
		kind:  .cstring
		delim: delim
		value: parse_string_expr_value(tok.lexeme)
		hints: .const | .compile_time_const
	})
}

// infix_expr parses code like `<left expr> <operator> <right expr>`. For example: `a + b`.
// An "infix expression" is also known as "binary expression" and LED/Left Denotation/led
pub fn infix_expr(mut p Parser, left ast.ExprId) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok_operator := p.cur()
	p.next()
	right := p.expr(tok_operator.precedence())
	return p.ast.make_expr(ast.InfixExpr{
		pos:      tok_operator.pos()
		left:     left
		operator: tok_operator
		right:    right
	})
}

// if_prefix_expr parses `if` in expression position (e.g. `x :: if cond { 1 } else { 2 }`)
pub fn if_prefix_expr(mut p Parser) ast.ExprId {
	return p.if_expr(true)
}

// match_prefix_expr parses `match` in expression position (e.g. `x :: match v { ... }`)
pub fn match_prefix_expr(mut p Parser) ast.ExprId {
	return p.match_expr(true)
}

// prefix_expr parses code like `-<expr>` where `-` is the prefix.
// An "prefix expression" is also known as NUD/Null Denotation/nud.
pub fn prefix_expr(mut p Parser) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok_operator := p.cur()

	if tok_operator.kind == .amp {
		// NOTE: The special case `&<Type>(<expr>)` (a reference cast, not address-of).
		mut depth := i8(1)
		for p.peek(depth).kind == .amp {
			depth++
			if depth == 255 {
				return p.error_expr('(${@FILE_LINE}) too many reference characters `&`. Use fewer `&` in `&&&&&<Type>`',
					pos: tok_operator.pos().length(depth)
				)
			}
		}
		type_tok := p.peek(depth)
		after := p.peek(depth + 1)
		if after.kind == .lpar && type_tok.kind == .ident
			&& (w.is_primitive_type_ident(type_tok.lexeme) || w.is_type_ident(type_tok.lexeme)) {
			result := p.cast_expr()
			p.next() // eat `)`
			return result
		}
	}
	p.next()
	right := p.expr(.prefix)
	return p.ast.make_expr(ast.PrefixExpr{
		pos:      tok_operator.pos()
		operator: tok_operator
		right:    right
	})
}

// assignment_expr (Infix/LED)
pub fn assignment_expr(mut p Parser, left ast.ExprId) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok_operator := p.cur()

	// De-sugar `<left>++` to `<left> = <left> + 1`
	if tok_operator.kind == .plus_plus {
		p.next()
		one := p.ast.make_expr(number_expr('', token.make(.number, '1', tok_operator.pos())))
		infix := p.ast.make_expr(ast.InfixExpr{
			pos:      tok_operator.pos()
			left:     left
			operator: token.make(.plus, '+', tok_operator.pos())
			right:    one
		})
		return p.ast.make_expr(ast.AssignExpr{
			pos:      tok_operator.pos()
			left:     left
			operator: token.make(.assign, '=', tok_operator.pos())
			right:    infix
		})
	} else if tok_operator.kind == .dash_dash {
		// De-sugar `<left>--` to `<left> = <left> - 1`
		p.next()
		one := p.ast.make_expr(number_expr('', token.make(.number, '1', tok_operator.pos())))
		infix := p.ast.make_expr(ast.InfixExpr{
			pos:      tok_operator.pos()
			left:     left
			operator: token.make(.dash, '-', tok_operator.pos())
			right:    one
		})
		return p.ast.make_expr(ast.AssignExpr{
			pos:      tok_operator.pos()
			left:     left
			operator: token.make(.assign, '=', tok_operator.pos())
			right:    infix
		})
	}
	p.next()
	right := p.expr(tok_operator.precedence())

	// Map compound assignment operator to its binary operator for de-sugaring.
	// `<left> X= <right>` -> `<left> = <left> X <right>`
	binary_op := match tok_operator.kind {
		.assign { token.Kind.assign }
		.plus_assign { token.Kind.plus }
		.dash_assign { token.Kind.dash }
		.star_assign { token.Kind.star }
		.slash_assign { token.Kind.slash }
		.mod_assign { token.Kind.mod }
		.and_assign { token.Kind.amp }
		.or_assign { token.Kind.pipe }
		.xor_assign { token.Kind.xor }
		.left_shift_assign { token.Kind.left_shift }
		.right_shift_assign { token.Kind.right_shift }
		.unsigned_right_shift_assign { token.Kind.unsigned_right_shift }
		.boolean_and_assign { token.Kind.and }
		.boolean_or_assign { token.Kind.or }
		else { panic('(${@FILE_LINE}) unhandled compound assignment operator: ${tok_operator.kind}') }
	}

	if binary_op == .assign {
		return p.ast.make_expr(ast.AssignExpr{
			pos:      tok_operator.pos()
			left:     left
			operator: tok_operator
			right:    right
		})
	}

	// De-sugar `<left> <op>= <right>` to `<left> = <left> <op> <right>`
	infix := p.ast.make_expr(ast.InfixExpr{
		pos:      tok_operator.pos()
		left:     left
		operator: token.make(binary_op, tok_operator.lexeme.trim_right('='), tok_operator.pos())
		right:    right
	})
	return p.ast.make_expr(ast.AssignExpr{
		pos:      tok_operator.pos()
		left:     left
		operator: token.make(.assign, '=', tok_operator.pos())
		right:    infix
	})
}

pub fn call_expr(mut p Parser, left ast.ExprId) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok := p.cur()
	start_pos := tok.pos()

	// NOTE: no "p.expect(.lpar) or { ... }" here since the caller (primary_expr) does a p.next()...
	if tok.kind != .lpar {
		return p.error_expr('(${@FILE_LINE}) could not parse call expression. Expected "(", but got "${tok.lexeme}"',
			pos: start_pos
		)
	}

	mut expr := left
	for !p.done() {
		if p.match(.lpar) {
			expr = finish_call(mut p, start_pos, expr)
		} else {
			break
		}
	}

	return expr
}

fn finish_call(mut p Parser, start_pos w.Pos, callee ast.ExprId) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok := p.cur()
	mut arguments := []ast.ExprId{}

	if tok.kind != .rpar {
		for !p.done() {
			arguments << p.expr(.lowest)
			if p.match(.comma) {
				continue
			}
			break
		}
	}

	if arguments.len > w.c_max_fn_parameters {
		return p.error_expr('(${@FILE_LINE}) argument list of call is longer than the allowed ${w.c_max_fn_parameters}',
			pos: start_pos.extend(p.cur().pos())
		)
	}

	// paren :=
	p.expect(.rpar) or {
		return p.error_expr('(${@FILE_LINE}) could not parse end of call expression: ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	if p.mode == .normal {
		callee_expr := p.ast.expr(callee)
		if callee_expr is ast.MemberExpr {
			left_expr := p.ast.expr(callee_expr.left)
			if left_expr is ast.IdentExpr {
				key := p.facts.key // ScopeKey.from_id(expr.scope_id)
				ident_left := left_expr.value
				var_opt, _ := p.facts.find_var(ident_left, key)
				if var_opt != none {
					resolved := p.facts.resolve_type(var_opt.type, key, ptr: false)
					match resolved {
						types.Struct, types.Union, types.Enum, types.Array, types.String,
						types.Rune, types.Alias {
							// Insert receiver as first argument to match method param order:
							// params[0] is always the receiver, mapped to local 0 in the compiler.
							// Using insert(0, ...) instead of append (<<) ensures the receiver
							// ends up at the correct stack position regardless of explicit arg count.
							if !types.Type(resolved).is_fn_ptr_field(callee_expr.ident) {
								arguments.insert(0, callee_expr.left)
							}
						}
						types.Primitive {
							arguments.insert(0, callee_expr.left)
						}
						types.Pointer {
							inner := p.facts.resolve_type(resolved.type, key, ptr: true)
							if inner is types.Struct || inner is types.Union || inner is types.Enum
								|| inner is types.Alias {
								if !inner.is_fn_ptr_field(callee_expr.ident) {
									arguments.insert(0, callee_expr.left)
								}
							}
						}
						else {}
					}
				}
			} else if left_expr is ast.ContextExpr {
				arguments.insert(0, callee_expr.left)
			} else if left_expr is ast.BasicLitExpr {
				if left_expr.kind in [.rune, .string, .bool, .integer, .float] {
					arguments.insert(0, callee_expr.left)
				}
			} else if left_expr is ast.CallExpr {
				// Method called on a return value, e.g. `fn_ret_struct(...).method()`.
				key := p.facts.key
				inner_callee := p.ast.expr(left_expr.callee)
				if inner_callee is ast.IdentExpr {
					fn_type_opt, _ := p.facts.find_type(inner_callee.value, key)
					if fn_type := fn_type_opt {
						if fn_type is types.FnType {
							if ret_type := fn_type.return_type {
								resolved := p.facts.resolve_type(ret_type, key, ptr: true)
								match resolved {
									types.Struct, types.Union, types.Enum, types.Array,
									types.String, types.Rune, types.Alias {
										if !types.Type(resolved).is_fn_ptr_field(callee_expr.ident) {
											arguments.insert(0, callee_expr.left)
										}
									}
									types.Primitive {
										arguments.insert(0, callee_expr.left)
									}
									types.Pointer {
										inner := p.facts.resolve_type(resolved.type, key,
											ptr: true
										)
										if inner is types.Struct || inner is types.Union
											|| inner is types.Enum || inner is types.Alias {
											if !inner.is_fn_ptr_field(callee_expr.ident) {
												arguments.insert(0, callee_expr.left)
											}
										}
									}
									else {}
								}
							}
						}
					}
				}
			}
		}
	}

	return p.ast.make_expr(ast.CallExpr{
		pos:      start_pos
		callee:   callee
		args:     arguments
		scope_id: p.facts.cur_scope_id()
	})
}

// index_expr parses code like `<left expr>[<index expr>]`
pub fn index_expr(mut p Parser, left ast.ExprId) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}

	tok := p.cur()
	start_pos := tok.pos()

	p.expect(.lsbr) or {
		return p.error_expr('(${@FILE_LINE}) could not parse end of index access expression: ${err.msg()}',
			pos: p.cur().pos()
		)
	}
	if tok.kind != .lsbr {
		return p.error_expr('(${@FILE_LINE}) could not parse index access expression.',
			pos: start_pos
		)
	}

	mut idx_expr := p.expr(.lowest)

	p.expect(.rsbr) or {
		return p.error_expr('(${@FILE_LINE}) could not parse end of index access expression: ${err.msg()}',
			pos: p.cur().pos()
		)
	}
	return p.ast.make_expr(ast.IndexExpr{
		left:  left
		index: idx_expr
	})
}

// fn_expr parses code like `fn <(r Receiver)> <ident>(<parameter,>?) <{block stmt}>`
pub fn (mut p Parser) fn_expr() ast.ExprId {
	return fn_expr(mut p)
}

// fn_expr_starts_method_receiver returns `true` if the parser is at the start of a method receiver,
//
// NOTE: Disambiguates `fn (a int) ...` (method on int) from anonymous fns like `fn (a int) int { ... }` or `fn (a int) { ... }`
// a method *must* be followed by `<method_name>(` after ending `)`.
fn (mut p Parser) fn_expr_starts_method_receiver() bool {
	if p.cur().kind != .lpar {
		return false
	}
	// `) <ident> (` is unique to a method declaration.
	recv_ident, ri := p.peek_over(1, p.index)
	if recv_ident.kind != .ident {
		return false
	}
	mut tok, mut idx := p.peek_over(1, ri)
	if tok.kind == .amp {
		tok, idx = p.peek_over(1, idx)
	}
	tok, idx = p.peek_over(1, idx)
	if tok.kind != .rpar {
		return false
	}
	tok, idx = p.peek_over(1, idx)
	if tok.kind != .ident {
		return false
	}
	tok, _ = p.peek_over(1, idx)
	return tok.kind == .lpar
}

// fn_expr parses code like `fn <(r Receiver)> <ident>(<parameter,>?) <{block stmt}>`
pub fn fn_expr(mut p Parser) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	start_pos := p.cur().pos()
	p.expect(.key_fn) or {
		return p.error_expr('(${@FILE_LINE}) error parsing start of function declaration statement ${err.msg()}',
			pos: start_pos
		)
	}
	mut scope_def := p.scope()
	scope_def_id := p.facts.cur_scope_id()

	mut captures := []string{}
	mut is_method := false
	mut receiver_ident := token.make(.error, '', start_pos)
	mut receiver_type := types.Type(types.Err{
		value: w.WError{
			area: .parser
			pos:  start_pos
		}
	})
	if p.fn_expr_starts_method_receiver() {
		p.expect(.lpar) or {
			return p.error_expr('(${@FILE_LINE}) error parsing start of receiver for method declaration statement ${err.msg()}',
				pos: p.cur().pos()
			)
		}

		// receiver for method
		receiver_ident = p.cur()
		p.expect(.ident) or {
			return p.error_expr('(${@FILE_LINE}) error parsing receiver ident of method declaration statement ${err.msg()}',
				pos: p.cur().pos()
			)
		}
		receiver_type = p.type()
		p.expect(.rpar) or {
			return p.error_expr('(${@FILE_LINE}) no ")" found at end of method declaration statement ${err.msg()}',
				pos: start_pos.extend(p.cur().pos())
			)
		}
		is_method = true
	} else {
		// Captured variables
		if p.match(.lsbr) {
			for !p.done() {
				capture_ident := p.cur()
				p.expect(.ident) or {
					return p.error_expr('(${@FILE_LINE}) no identifier found in capture list for function declaration statement ${err.msg()}',
						pos: p.cur().pos()
					)
				}
				captures << capture_ident.lexeme
				if p.match(.comma) {
					continue
				}
				break
			}
			p.expect(.rsbr) or {
				return p.error_expr('(${@FILE_LINE}) no "]" found at end of capture list for function declaration statement ${err.msg()}',
					pos: p.cur().pos()
				)
			}
		}
	}

	if p.state.decl_stack.len == 0 {
		// NOTE: This accounts for when parsing inline anonymous functions like:
		// `thrice(fn (a int) { println(a) })`
		p.state.decl_stack << DeclData{
			hints: .const | .compile_time_const
		}
		// Pop them again after parsing for a sanitized stack
		defer(fn) { p.state.decl_stack.pop() }
	}

	mut decl_data := p.state.decl_stack.pop()
	// Guarantees an ident for *all* functions
	ident := if p.match(.ident) {
		p.peek(-1).lexeme
	} else {
		if decl_data.ident == '' || decl_data.ident == scope_def_id.all_after_last('.') {
			p.state.anonymous++
			'anon_${p.state.anonymous}'
		} else {
			decl_data.ident
		}
	}
	decl_data.ident = ident
	p.state.decl_stack << decl_data

	if captures.len > w.c_max_closure_captures {
		return p.error_expr('(${@FILE_LINE}) capture list of "${ident}" is longer than the allowed ${w.c_max_closure_captures}',
			pos: start_pos.extend(p.cur().pos())
		)
	}

	p.expect(.lpar) or {
		return p.error_expr('(${@FILE_LINE}) no "(" found in function "${ident}" declaration statement ${err.msg()}',
			pos: p.cur().pos()
		)
	}
	mut parameters := []ast.FnParameter{}

	if is_method {
		parameters << ast.FnParameter{
			pos:   receiver_ident.pos()
			ident: receiver_ident.lexeme
			type:  receiver_type
		}
	}

	for !p.done() && p.cur().kind != .rpar {
		param_ident := p.cur()
		p.expect(.ident) or {
			return p.error_expr('(${@FILE_LINE}) no identifier found in function "${ident}" parameters declaration statement ${err.msg()}',
				pos: p.cur().pos()
			)
		}

		type := p.type()
		parameter := ast.FnParameter{
			pos:   param_ident.pos()
			ident: param_ident.lexeme
			type:  type
		}

		parameters << parameter
		if p.match(.comma) {
			continue
		}
		break
	}

	if parameters.len > w.c_max_fn_parameters {
		return p.error_expr('(${@FILE_LINE}) parameter list of "${ident}" is longer than the allowed ${w.c_max_fn_parameters}',
			pos: start_pos.extend(p.cur().pos())
		)
	}

	p.expect(.rpar) or {
		return p.error_expr('(${@FILE_LINE}) could not parse end of "${ident}" call expression ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	mut return_type := ?types.Type(none)
	if p.cur().kind in [.ident, .key_fn, .amp] {
		return_type = p.type()
	}

	p.facts.scope_enter(ast.Expr(ast.FnExpr{
		ident:     ident
		is_method: is_method
		params:    parameters
	}))
	defer {
		p.facts.scope_leave(ast.Expr(ast.FnExpr{
			ident:     ident
			is_method: is_method
			params:    parameters
		}))
	}

	// open scope for this function or method
	mut scope_body := p.scope()
	// scope_body_key := p.facts.cur_scope_id()

	// Check for trailing `$foreign <ident>`.
	peek_foreign := p.peek(1)
	is_foreign := p.cur().kind == .dollar && peek_foreign.kind == .ident
		&& peek_foreign.lexeme == '${w.CompileTimeIdent.foreign}'

	if p.mode == .types && p.state.types_pass == 2 {
		// TODO: incapsulate this in a "p.register_type" method or something??
		fn_type := types.FnType{
			params:      parameters.type()
			return_type: return_type
		}
		if is_method {
			receiver := parameters[0]
			receiver_base_ident := receiver.type.ident(ptr: false)
			mut struct_scope := p.facts.scope(ScopeKey.from_id('${scope_def.name}.${receiver_base_ident}'))
			struct_scope.insert(ident, types.Type(fn_type)) or { panic(err) }
			// register the receiver in the function body scope
			base_tref := types.TRef{
				scope_id: scope_def.name
				ident:    receiver_base_ident
			}
			// TODO: guard against &&+ptr as receiver
			var := types.Var{
				// pos: node.pos
				ident: receiver.ident
				type:  if receiver.type is types.Pointer {
					types.Type(types.Pointer{
						type: base_tref
					})
				} else {
					types.Type(base_tref)
				}
			}
			scope_body.insert(receiver.ident, var) or { panic(err) }
		} else {
			obj_opt, _ := p.facts.find_object(ident, p.facts.key)
			if obj_opt == none {
				mut k := p.facts.key
				k.pop()
				mut fn_s := p.facts.scope(k)
				fn_s.insert(ident, types.Type(fn_type)) or { panic(err) }
			}
		}
	}
	// Register parameter types
	for i, parameter in parameters {
		if is_method && i == 0 {
			continue
		}
		var := types.Var{
			// pos: node.pos
			ident: parameter.ident
			type:  parameter.type
		}
		if scope_body.find(parameter.ident) == none {
			scope_body.insert(parameter.ident, var) or { panic(err) }
		}
	}

	if p.mode == .normal {
		if !is_method {
			fqi := '${scope_def.name}.${ident}'
			p.facts.solver.add_once(fqi, [])
		}
		// NOTE: for methods, the receiver is parameters[0], so the loop covers that case as well
		for parameter in parameters {
			if parameter.type !is types.Primitive && parameter.type !is types.Pointer {
				fqi := '${scope_def.name}.${parameter.type.ident(ptr: false)}'
				p.facts.solver.add_once('${fqi}.${ident}', [fqi])
			}
		}
	}

	// If `$foreign` no body `{ ... }` follows.
	if is_foreign {
		p.expect(.dollar) or {
			return p.error_expr('(${@FILE_LINE}) error parsing `\$foreign` declaration: ${err.msg()}',
				pos: p.cur().pos()
			)
		}
		p.expect(.ident) or {
			return p.error_expr('(${@FILE_LINE}) error parsing `\$foreign` declaration identifier: ${err.msg()}',
				pos: p.cur().pos()
			)
		}
		lib_tok := p.cur()
		p.expect(.ident) or {
			return p.error_expr('(${@FILE_LINE}) expected library identifier after `\$foreign`: ${err.msg()}',
				pos: p.cur().pos()
			)
		}
		foreign_lib := lib_tok.lexeme

		mut foreign_symbol := ''
		if p.cur().kind == .string {
			// The optional `<symbol>` in `$foreign <lib> '<symbol>'`
			sym_tok := p.cur()
			sym_pos := sym_tok.pos()
			p.expect(.string) or {
				return p.error_expr('(${@FILE_LINE}) error parsing `\$foreign` symbol literal: ${err.msg()}',
					pos: p.cur().pos()
				)
			}
			foreign_symbol = parse_string_expr_value(sym_tok.lexeme)
			if foreign_symbol == ident {
				return p.error_expr('(${@FILE_LINE}) `\$foreign` symbol "${foreign_symbol}" and function name "${ident}" are the same. Use just `\$foreign ${foreign_lib}`',
					pos: sym_pos
				)
			}
		}

		// modifiy the type of the function
		if p.mode == .types && p.state.types_pass == 2 {
			_, mut fn_scope := p.facts.find_type_or_error(ident, p.facts.key) or {
				return p.error_expr('(${@FILE_LINE}) expected previously defined function type for ${ident} (`\$foreign ${foreign_lib}`): ${err.msg()}',
					pos: start_pos.extend(p.cur().pos())
				)
			}
			foreign_type_var, _ := p.facts.find_var_or_error(foreign_lib, p.facts.key) or {
				return p.error_expr('(${@FILE_LINE}) type of "${foreign_lib}" (should be `\$foreign ${foreign_lib}`) should have a known var type at this point: ${err.msg()}',
					pos: start_pos.extend(p.cur().pos())
				)
			}
			fn_type := types.FnType{
				params:      parameters.type()
				return_type: return_type
				foreign:     types.Foreign{
					type:   foreign_type_var.type
					symbol: foreign_symbol
				}
			}
			fn_scope.update(ident, types.Type(fn_type)) or { panic(err) }
		}

		foreign_body := p.ast.make_stmt(ast.BlockStmt{
			pos:       p.cur().pos()
			is_scoped: false
		})
		return p.ast.make_expr(ast.FnExpr{
			pos:         start_pos
			ident:       ident
			scope_id:    scope_def_id
			is_method:   is_method
			captures:    captures
			params:      parameters
			body:        foreign_body
			return_type: return_type
			foreign:     ast.Foreign{
				lib:    foreign_lib
				symbol: foreign_symbol
			}
		})
	}

	body := p.block_stmt(is_scoped: false)
	body_stmt := p.ast.stmt(body)
	if body_stmt is ast.ErrorStmt {
		return p.ast.make_expr(ast.ErrorExpr{
			pos:   body_stmt.pos
			value: body_stmt.value
		})
	}

	return p.ast.make_expr(ast.FnExpr{
		pos:         start_pos
		ident:       ident
		scope_id:    scope_def_id
		is_method:   is_method
		captures:    captures
		params:      parameters
		body:        body
		return_type: return_type
	})
}

// member_expr parses code like `<left>.<ident>`.
pub fn member_expr(mut p Parser, left ast.ExprId) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok := p.cur()
	start_pos := tok.pos()

	p.expect(.dot) or {
		return p.error_expr('(${@FILE_LINE}) could not parse member access expression: ${err.msg()}',
			pos: start_pos
		)
	}
	ident := p.cur()
	p.expect(.ident) or {
		return p.error_expr('(${@FILE_LINE}) could not parse identifier of member access expression: ${err.msg()}',
			pos: ident.pos()
		)
	}

	member_expr := ast.MemberExpr{
		pos:      start_pos
		ident:    ident.lexeme
		left:     left
		scope_id: p.facts.cur_scope_id()
	}

	if p.mode == .normal {
		leftmost := member_expr.left_most(p.ast)
		// left_expr := p.ast.expr(left)
		if leftmost is ast.IdentExpr {
			l_ident := leftmost.value
			r_ident := ident.lexeme

			// TODO: handle module idents
			l_var_obj, l_var_scope := p.facts.find_var_or_error(l_ident, p.facts.key) or {
				// Check if it's a type name (e.g. enum field access: `Type.circle`)
				type_opt, _ := p.facts.find_type(l_ident, p.facts.key)
				if type_obj := type_opt {
					if type_obj is types.Enum {
						return p.ast.make_expr(member_expr)
					}
				}
				if l_ident !in p.facts.stats.all_imports {
					$if todo ? {
						eprintln('TODO: (${@FILE_LINE}) could not get var of left ident "${l_ident}" in member expr, that is a sign of incomplete type parsing: ${err.msg()}.')
					}
				} else {
					$if todo ? {
						eprintln('TODO: (${@FILE_LINE}) type of ident "${l_ident}", is an import and should be dealt with after imports?')
					}
				}
				return p.ast.make_expr(member_expr)
			}

			resolved_type := p.facts.resolve_type(l_var_obj.type, p.facts.key, ptr: false)
			if resolved_type is types.Array {
				// Only track method dependencies, not field access
				l_type_obj, l_type_scope := p.facts.find_type_or_error(w.c_builtin_array_ident,
					p.facts.key) or {
					// Array type may not be loaded yet (e.g. during early types pass)
					return p.ast.make_expr(member_expr)
				}
				if l_type_obj is types.Struct {
					if !l_type_obj.has_field(r_ident) {
						fqi := l_var_scope.name
						dep_fqi := '${l_type_scope.name}.${w.c_builtin_array_ident}.${r_ident}'
						p.facts.solver.add_once(fqi, [dep_fqi])
					}
				}
			} else {
				l_var_obj_ident := l_var_obj.type.ident(ptr: false)

				l_type_obj, l_type_scope := p.facts.find_type_or_error(l_var_obj_ident,
					p.facts.key, module_scopes: true) or {
					panic('(${@FILE_LINE}) could not get type of left ident "${l_var_obj_ident}" in member expr, that is a sign of incomplete type parsing: ${err.msg()}')
				}

				if l_type_obj is types.Struct || l_type_obj is types.Union {
					// TODO: how to handle `&Struct` ??
					fqi := l_var_scope.name
					// l_var_obj.type.ident()
					dep_fqi := '${l_type_scope.name}.${l_type_obj.ident()}.${r_ident}'
					p.facts.solver.add_once(fqi, [dep_fqi])
				}
			}
		} else if leftmost is ast.CallExpr {
		} else if leftmost is ast.ContextExpr {
		} else if leftmost is ast.BasicLitExpr {
		} else if leftmost is ast.IndexExpr {
			// TODO: only disallow for pointers, not for e.g. array of structs: `arr[0].field`
			return p.error_expr('member access on index expression is not supported; pointer index returns a byte, not a struct',
				pos: member_expr.pos
			)
		} else {
			panic('(${@FILE_LINE}) left-most of MemberExpr should always be an identifier, a call or context expression, but got "${leftmost.type_name()}"')
		}
	}
	return p.ast.make_expr(member_expr)
}

// <ident>{ f1: <expr>, f2: ... }
pub fn (mut p Parser) union_or_struct_init_expr() ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}
	if p.skip() {
		return p.ast.make_expr(ast.error_expr('(${@FILE_LINE}) skip ${@FN}'))
	}
	mut tok := p.cur()
	start_pos := tok.pos()
	ident := tok

	p.expect(.ident) or {
		return p.error_expr('(${@FILE_LINE}) could not parse init expression: ${err.msg()}',
			pos: start_pos
		)
	}
	if !w.is_type_ident(ident.lexeme) {
		return p.error_expr('(${@FILE_LINE}) expected a type identifier in init expression',
			pos: start_pos
		)
	}

	mut is_union := false
	if p.mode == .normal {
		// TODO: should probably be in a CAT check step - not checked in CI/tests currently
		type_type, _ := p.facts.find_type_or_error(ident.lexeme, p.facts.key) or {
			return p.error_expr('(${@FILE_LINE}) expected struct or union type for "${ident.lexeme}" but no type was found: ${err.msg()}',
				pos: start_pos
			)
		}
		if type_type is types.Union {
			is_union = true
		} else if type_type !is types.Struct {
			return p.error_expr('(${@FILE_LINE}) expected struct or union type for "${ident.lexeme}" got "${type_type.type_name()}" instead',
				pos: start_pos
			)
		}
	}

	mut fields := []ast.KeyValueExpr{}

	// {...}
	if p.match(.lcbr) {
		tok = p.cur()
		for !p.done() && tok.kind != .rcbr {
			key_expr := p.expr(.lowest)

			p.expect(.colon) or {
				kind_str := if is_union { 'union' } else { 'struct' }
				return p.error_expr('(${@FILE_LINE}) could not parse ${kind_str} init field expression: ${err.msg()}',
					pos: p.cur().pos()
				)
			}

			value_expr := p.expr(.lowest)
			// TODO: limit amount of entries!?
			fields << ast.KeyValueExpr{
				key:   key_expr
				value: value_expr
			}
			if p.match(.comma) {
				if p.check(.rcbr) {
					// Allow trailing `,`. E.g.: Struct{1 ,2, 3,}
					break
				}
				continue
			}
			tok = p.cur()
		}
		if p.cur().kind != .rcbr {
			kind_str := if is_union { 'union' } else { 'struct' }
			return p.error_expr('(${@FILE_LINE}) expected .rcbr ("}") but got "${p.cur().kind}" at end of ${kind_str} init expression.',
				pos: start_pos.extend(p.cur().pos())
			)
		}
	}

	return p.ast.make_expr(ast.UnionOrStructInitExpr{
		pos:        start_pos
		type_ident: ident.lexeme
		is_union:   is_union
		fields:     fields
	})
}

pub fn (mut p Parser) array_init_expr() ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}

	mut tok := p.cur()
	start_pos := tok.pos()
	p.expect(.lsbr) or {
		return p.error_expr('(${@FILE_LINE}) could not parse array init expression: ${err.msg()}',
			pos: start_pos
		)
	}
	mut type := types.Type(types.Err{
		value: w.WError{
			area: .parser
			pos:  start_pos
			text: '(${@FILE_LINE}) could not resolve type for array'
		}
	})
	if p.match(.rsbr) {
		// []<type>{<init>}
		type = p.type()
		if type.is_unknown() {
			return p.error_expr('(${@FILE_LINE}) expected a known type for array',
				pos: p.cur().pos()
			)
		}
		p.expect(.lcbr) or {
			return p.error_expr('(${@FILE_LINE}) could not parse array initializer expression: ${err.msg()}',
				pos: start_pos.extend(p.cur().pos())
			)
		}
		// TODO: rest of the owl...

		// NOTE: no "p.expect(.rcbr) or { ... }" here since the caller (primary_expr) does a p.next()...
		if !p.check(.rcbr) {
			return p.error_expr('(${@FILE_LINE}) could not parse end of array initializer expression: expected "}" got ".${p.cur().kind}"',
				pos: start_pos.extend(p.cur().pos())
			)
		}
		return p.ast.make_expr(ast.ArrayInitExpr{
			pos:  start_pos
			type: type
			len:  p.ast.make_expr(ast.BasicLitExpr{
				pos:   start_pos
				kind:  .integer
				value: '0'
			})
		})
	}

	tok = p.cur()
	mut exprs := []ast.ExprId{}
	if tok.kind != .rsbr {
		for !p.done() {
			exprs << p.expr(.lowest)
			// TODO: limit amount of entries!?
			if p.match(.comma) {
				if p.check(.rsbr) {
					// Allow trailing `,`. E.g.: [1 ,2, 3,]
					break
				}
				continue
			}
			break
		}
	}
	// NOTE: no "p.expect(.rsbr) or { ... }" here since the caller (primary_expr) does a p.next()...
	if p.cur().kind != .rsbr {
		return p.error_expr('(${@FILE_LINE}) unexpected token "${tok.kind}" after array init expression.',
			pos: start_pos.extend(p.cur().pos())
		)
	}

	if exprs.len > 0 {
		type = p.infer_default_type_from_expr(p.ast.expr(exprs[0]))
	}
	if type.is_unknown() {
		return p.error_expr('(${@FILE_LINE}) could not infer type for array.',
			pos: start_pos
		)
	}

	return p.ast.make_expr(ast.ArrayInitExpr{
		pos:   start_pos
		type:  type
		exprs: exprs
		// init  ExprId
		// cap   ExprId
		len: p.ast.make_expr(ast.BasicLitExpr{
			pos:   start_pos
			kind:  .integer
			value: '${exprs.len}'
		})
	})
}

pub fn (mut p Parser) map_init_expr() ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}

	mut tok := p.cur()
	start_pos := tok.pos()
	p.expect(.hash) or {
		return p.error_expr('(${@FILE_LINE}) could not parse map init expression: ${err.msg()}',
			pos: start_pos
		)
	}

	mut key_type := types.Type(types.Err{
		value: p.make_w_error('(${@FILE_LINE}) could not resolve key type for map',
			pos: start_pos
		)
	})
	mut value_type := types.Type(types.Err{
		value: p.make_w_error('(${@FILE_LINE}) could not resolve value type for map',
			pos: start_pos
		)
	})
	mut kv_exprs := []ast.KeyValueExpr{}

	// #{...}
	if p.match(.lcbr) {
		tok = p.cur()
		if tok.kind != .rcbr {
			for !p.done() {
				kv_tok_start := p.cur()
				key_expr := p.expr(.lowest)
				p.expect(.colon) or {
					return p.error_expr('(${@FILE_LINE}) could not parse map key/value pair expression: ${err.msg()}',
						pos: kv_tok_start.pos().extend(p.cur().pos())
					)
				}

				value_expr := p.expr(.lowest)
				if kv_exprs.len == 0 {
					key_type = p.infer_default_type_from_expr(p.ast.expr(key_expr))
					value_type = p.infer_default_type_from_expr(p.ast.expr(value_expr))
				}
				// TODO: limit amount of entries!?
				kv_exprs << ast.KeyValueExpr{
					key:   key_expr
					value: value_expr
				}
				if p.match(.comma) {
					if p.check(.rcbr) {
						// Allow trailing `,`. E.g.: #{1 ,2, 3,}
						break
					}
					continue
				}
				break
			}
		} else {
			return p.error_expr('(${@FILE_LINE}) initialization of empty maps are not allowed. Use #[<type>]<type>{} instead',
				pos: start_pos.extend(p.cur().pos())
			)
		}
		if p.cur().kind != .rcbr {
			return p.error_expr('(${@FILE_LINE}) expected "}" but got "${p.cur().kind}" at end of map init expression.',
				pos: start_pos.extend(p.cur().pos())
			)
		}
	} else if p.match(.lsbr) {
		// #[<type>]<type>{...}
		tok = p.cur()
		key_type = p.type()
		p.expect(.rsbr) or {
			return p.error_expr('(${@FILE_LINE}) could not parse empty map type expression: ${err.msg()}',
				pos: start_pos.extend(p.cur().pos())
			)
		}
		value_type = p.type()
		p.expect(.lcbr) or {
			return p.error_expr('(${@FILE_LINE}) could not parse start of empty map init expression: ${err.msg()}',
				pos: start_pos.extend(p.cur().pos())
			)
		}
		// TODO: initializer

		// NOTE: no "p.expect(.rcbr) or { ... }" here since the caller (primary_expr) does a p.next()...
		if !p.check(.rcbr) {
			return p.error_expr('(${@FILE_LINE}) could not parse end of empty map init expression: expected "}" got ".${p.cur().kind}"',
				pos: start_pos.extend(p.cur().pos())
			)
		}
	}

	return p.ast.make_expr(ast.MapInitExpr{
		pos:        start_pos
		key_type:   key_type
		value_type: value_type
		kv_exprs:   kv_exprs
		// init  ExprId
		// cap   ExprId
		len: p.ast.make_expr(ast.BasicLitExpr{
			pos:   start_pos
			kind:  .integer
			value: '${kv_exprs.len}'
		})
	})
}

pub fn comp_time_expr(mut p Parser) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}

	p.expect(.dollar) or {
		return p.error_expr('(${@FILE_LINE}) parsing compile time expression failed: ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	tok := p.cur()
	start_pos := tok.pos()

	p.expect(.ident) or {
		return p.error_expr('(${@FILE_LINE}) could not parse identifier of compile time expression: ${err.msg()}',
			pos: start_pos
		)
	}
	ident := tok.lexeme

	compile_time_ident := w.CompileTimeIdent.from(ident) or {
		// TODO: add error test
		return p.error_expr('(${@FILE_LINE}) unsupported compile time expression type "${ident}": ${err.msg()}',
			pos: start_pos
		)
	}

	// $if in expression position: `x :: $if flag { a } $else { b }`
	if compile_time_ident == .if {
		inner := p.comptime_if_expr(true)
		if p.mode == .normal {
			p.facts.stats.comptime.if_expr++
		}
		return p.ast.make_expr(ast.CompTimeExpr{
			pos:   start_pos
			ident: compile_time_ident
			expr:  inner
		})
	}

	// Use higher binding power for $sizeof so that `$sizeof(int) + x` doesn't consume `+ x` as part of sizeof's inner expression.
	bp := if compile_time_ident == .sizeof { token.Precedence.call } else { token.Precedence.ltgt }
	expr := p.expr(bp) // TODO: the .ltgt may not work for all cases, it was adjusted for `assert $run ... == 24` in "tests/vm/compile_time_assert_run_const_in_main.w"

	if p.mode == .normal {
		match compile_time_ident {
			.run {
				p.facts.stats.comptime.run_expr++
			}
			.system_library {
				p.facts.stats.comptime.system_library_expr++
			}
			.library {
				p.facts.stats.comptime.library_expr++
			}
			.sizeof {
				p.facts.stats.comptime.sizeof_expr++
			}
			.foreign {}
			.if, .load, .import, .println, .print, .eprintln, .eprint, .error {}
		}
		if p.state.depth > 0 {
			mut decl_data := p.state.decl_stack.pop()
			decl_data.hints.clear(.compile_time_const)
			p.state.decl_stack << decl_data
		}
	}

	return p.ast.make_expr(ast.CompTimeExpr{
		pos:   start_pos
		ident: compile_time_ident
		expr:  expr
	})
}
