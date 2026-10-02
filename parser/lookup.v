// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module parser

import w.ast
import w.token

type PrefixFn = fn (mut Parser) ast.ExprId

type InfixFn = fn (mut Parser, ast.ExprId) ast.ExprId

fn (mut p Parser) register_infix(kind token.Kind, infix_fn InfixFn) {
	p.infix_lu[kind] = infix_fn
}

fn (mut p Parser) register_prefix(kind token.Kind, prefix_fn PrefixFn) {
	p.prefix_lu[kind] = prefix_fn
}

fn (mut p Parser) register_token_lookups() {
	// Assignment
	p.register_infix(.assign, assignment_expr)
	p.register_infix(.plus_plus, assignment_expr)
	p.register_infix(.dash_dash, assignment_expr)
	p.register_infix(.plus_assign, assignment_expr)
	p.register_infix(.dash_assign, assignment_expr)
	p.register_infix(.star_assign, assignment_expr)
	p.register_infix(.slash_assign, assignment_expr)
	p.register_infix(.mod_assign, assignment_expr)
	p.register_infix(.and_assign, assignment_expr)
	p.register_infix(.or_assign, assignment_expr)
	p.register_infix(.xor_assign, assignment_expr)
	p.register_infix(.left_shift_assign, assignment_expr)
	p.register_infix(.right_shift_assign, assignment_expr)
	p.register_infix(.unsigned_right_shift_assign, assignment_expr)
	p.register_infix(.boolean_and_assign, assignment_expr)
	p.register_infix(.boolean_or_assign, assignment_expr)

	// Logical
	p.register_infix(.and, infix_expr)
	p.register_infix(.or, infix_expr)
	// p.register_infix(.dot_dot, .logical, range_expr)

	// Membership (`k in m` / `k !in m`)
	p.register_infix(.key_in, infix_expr)
	p.register_infix(.not_in, infix_expr)

	// Relational
	p.register_infix(.lt, infix_expr)
	p.register_infix(.le, infix_expr)
	p.register_infix(.gt, infix_expr)
	p.register_infix(.ge, infix_expr)
	p.register_infix(.eq, infix_expr)
	p.register_infix(.ne, infix_expr)

	// Additive & Multiplicitave
	p.register_infix(.plus, infix_expr)
	p.register_infix(.dash, infix_expr)
	p.register_infix(.slash, infix_expr)
	p.register_infix(.star, infix_expr)
	p.register_infix(.mod, infix_expr)

	// Bitwise & Shift
	p.register_infix(.pipe, infix_expr)
	p.register_infix(.xor, infix_expr)
	p.register_infix(.amp, infix_expr)
	p.register_infix(.left_shift, infix_expr)
	p.register_infix(.right_shift, infix_expr)
	p.register_infix(.unsigned_right_shift, infix_expr)

	// Literals & Symbols
	p.register_prefix(.number, primary_expr)
	p.register_prefix(.string, primary_expr)
	p.register_prefix(.rune, primary_expr)
	p.register_prefix(.ident, primary_expr)
	p.register_prefix(.key_nil, primary_expr)
	p.register_prefix(.key_none, primary_expr)
	p.register_prefix(.key_true, primary_expr)
	p.register_prefix(.key_false, primary_expr)
	p.register_prefix(.lsbr, primary_expr) // Arrays
	p.register_prefix(.hash, primary_expr) // Hash Maps
	p.register_prefix(.dollar, comp_time_expr) // Compile time
	//
	// Unary/Prefix
	// nud(token.TYPEOF, parse_prefix_expr)
	p.register_prefix(.dash, prefix_expr)
	p.register_prefix(.not, prefix_expr)
	p.register_prefix(.amp, prefix_expr)
	p.register_prefix(.star, prefix_expr) // `*ptr` pointer dereference
	p.register_prefix(.bit_not, prefix_expr)
	// nud(token.OPEN_BRACKET, parse_array_literal_expr)
	//
	// Field / access / Computed / Call
	p.register_infix(.dot, member_expr)
	// led(token.OPEN_BRACKET, member, parse_member_expr)
	p.register_infix(.lpar, call_expr)
	p.register_infix(.lsbr, index_expr)
	//
	// Grouping Expr
	p.register_prefix(.lpar, grouping_expr)

	p.register_prefix(.key_fn, fn_expr)
	p.register_prefix(.key_context, context_expr)
	p.register_prefix(.key_if, if_prefix_expr)
	p.register_prefix(.key_match, match_prefix_expr)
	p.register_prefix(.key_spawn, spawn_expr)
	p.register_prefix(.key_chan, chan_init_expr)
	p.register_prefix(.arrow, arrow_prefix_expr)
	p.register_prefix(.key_select, select_expr)
	p.register_infix(.arrow, arrow_infix_expr)
	p.register_prefix(.dot, enum_value_expr)
	p.register_prefix(.at, comptime_const_expr)
}
