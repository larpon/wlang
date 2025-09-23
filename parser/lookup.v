module parser

import w.ast
import w.token

// pub enum BindingPower {
// 	default
// 	comma
// 	assignment
// 	logical
// 	relational
// 	additive
// 	multiplicative
// 	unary
// 	call
// 	member // fields / methods
// 	primary
// }

// type StmtFunc = fn (mut Parser) ast.Stmt

type PrefixFn = fn (mut Parser) ast.Expr

type InfixFn = fn (mut Parser, ast.Expr) ast.Expr

fn (mut p Parser) register_infix(kind token.Kind, infix_fn InfixFn) {
	// p.bp_lu[kind] = bp
	p.infix_lu[kind] = infix_fn
}

fn (mut p Parser) register_prefix(kind token.Kind, prefix_fn PrefixFn) {
	p.prefix_lu[kind] = prefix_fn
}

// fn (mut p Parser) register_stmt(kind token.Kind, stmt_fn StmtFunc) {
// 	p.bp_lu[kind] = .default
// 	p.stmt_lu[kind] = stmt_fn
// }
//
fn (mut p Parser) register_token_lookups() {
	// Null Denotation (Prefix/NUD/nud) - "nothing on the left side"
	// Left Denotation (Infix/LED/led) - "something on the left side"

	// Assignment
	p.register_infix(.assign, assignment_expr)
	p.register_infix(.plus_plus, assignment_expr)
	p.register_infix(.plus_assign, assignment_expr)
	p.register_infix(.dash_assign, assignment_expr)
	p.register_infix(.star_assign, assignment_expr)
	p.register_infix(.slash_assign, assignment_expr)

	// Logical
	p.register_infix(.and, binary_expr)
	p.register_infix(.or, binary_expr)
	// p.register_infix(.dot_dot, .logical, range_expr)

	// Relational
	p.register_infix(.lt, binary_expr)
	p.register_infix(.le, binary_expr)
	p.register_infix(.gt, binary_expr)
	p.register_infix(.ge, binary_expr)
	p.register_infix(.eq, binary_expr)
	p.register_infix(.ne, binary_expr)

	// Additive & Multiplicitave
	p.register_infix(.plus, binary_expr)
	p.register_infix(.dash, binary_expr)
	p.register_infix(.slash, binary_expr)
	p.register_infix(.star, binary_expr)
	// led(token.PERCENT, multiplicative, parse_binary_expr)

	// Literals & Symbols
	p.register_prefix(.number, primary_expr)
	p.register_prefix(.string, primary_expr)
	p.register_prefix(.ident, primary_expr)
	p.register_prefix(.key_true, primary_expr)
	p.register_prefix(.key_false, primary_expr)
	//
	// Unary/Prefix
	// nud(token.TYPEOF, parse_prefix_expr)
	p.register_prefix(.dash, prefix_expr)
	p.register_prefix(.not, prefix_expr)
	// nud(token.OPEN_BRACKET, parse_array_literal_expr)
	//
	// Field access / Computed // Call
	p.register_infix(.dot, member_expr)
	// led(token.OPEN_BRACKET, member, parse_member_expr)
	p.register_infix(.lpar, call_expr)
	//
	// Grouping Expr
	p.register_prefix(.lpar, grouping_expr)

	p.register_prefix(.key_fn, fn_expr)
}
