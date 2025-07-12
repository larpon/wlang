module parser

import w.ast
import w.token

pub enum BindingPower {
	default
	comma
	assignment
	logical
	relational
	additive
	multiplicative
	unary
	call
	// member // TODO: copy-pasta
	primary
}

type StmtFunc = fn (mut Parser) ast.Stmt

type NudFunc = fn (mut Parser) ast.Expr

type LedFunc = fn (mut Parser, ast.Expr, BindingPower) ast.Expr

fn (mut p Parser) register_led(kind token.Kind, bp BindingPower, led_fn LedFunc) {
	p.bp_lu[kind] = bp
	p.led_lu[kind] = led_fn
}

fn (mut p Parser) register_nud(kind token.Kind, nud_fn NudFunc) {
	p.nud_lu[kind] = nud_fn
}

// fn (mut p Parser) register_stmt(kind token.Kind, stmt_fn StmtFunc) {
// 	p.bp_lu[kind] = .default
// 	p.stmt_lu[kind] = stmt_fn
// }
//
fn (mut p Parser) register_token_lookups() {
	// Null Denotation (NUD/nud) - "nothing on the left side"
	// Left Denotation (LED/led) - "something on the left side"

	// Assignment
	p.register_led(.assign, .assignment, assignment_expr)
	p.register_led(.plus_plus, .assignment, assignment_expr)
	p.register_led(.plus_assign, .assignment, assignment_expr)
	p.register_led(.dash_assign, .assignment, assignment_expr)
	p.register_led(.star_assign, .assignment, assignment_expr)
	p.register_led(.slash_assign, .assignment, assignment_expr)
	//
	// Logical
	p.register_led(.and, .logical, binary_expr)
	p.register_led(.or, .logical, binary_expr)
	// p.register_led(.dot_dot, .logical, range_expr)
	//
	// // Relational
	p.register_led(.lt, .relational, binary_expr)
	p.register_led(.le, .relational, binary_expr)
	p.register_led(.gt, .relational, binary_expr)
	p.register_led(.ge, .relational, binary_expr)
	p.register_led(.eq, .relational, binary_expr)
	p.register_led(.ne, .relational, binary_expr)

	// Additive & Multiplicitave
	p.register_led(.plus, .additive, binary_expr)
	p.register_led(.dash, .additive, binary_expr)
	p.register_led(.slash, .multiplicative, binary_expr)
	p.register_led(.star, .multiplicative, binary_expr)
	// led(token.PERCENT, multiplicative, parse_binary_expr)
	//
	// Literals & Symbols
	p.register_nud(.number, primary_expr)
	p.register_nud(.string, primary_expr)
	p.register_nud(.ident, primary_expr)
	p.register_nud(.key_true, primary_expr)
	p.register_nud(.key_false, primary_expr)
	//
	// // Unary/Prefix
	// nud(token.TYPEOF, parse_prefix_expr)
	p.register_nud(.dash, prefix_expr)
	// nud(token.NOT, parse_prefix_expr)
	// nud(token.OPEN_BRACKET, parse_array_literal_expr)
	//
	// // Member / Computed // Call
	// led(token.DOT, member, parse_member_expr)
	// led(token.OPEN_BRACKET, member, parse_member_expr)
	// led(token.OPEN_PAREN, call, parse_call_expr)
	//
	// // Grouping Expr
	p.register_nud(.lpar, grouping_expr)
	// nud(token.FN, defalt_bp, parse_fn_expr)
	// nud(token.NEW, defalt_bp, fn(p *parser) ast.Expr {
	// 	p.advance()
	// 	classInstantiation := parse_expr(p, defalt_bp)
	//
	// 	return ast.NewExpr{
	// 		Instantiation: ast.ExpectExpr[ast.CallExpr](classInstantiation),
	// 	}
	// })
	//
}

type TypeNudFunc = fn (mut Parser) ast.Type

type TypeLedFunc = fn (mut Parser, ast.Type, BindingPower) ast.Type

fn (mut p Parser) register_type_led(kind token.Kind, bp BindingPower, led_fn TypeLedFunc) {
	p.type_bp_lu[kind] = bp
	p.type_led_lu[kind] = led_fn
}

fn (mut p Parser) register_type_nud(kind token.Kind, nud_fn TypeNudFunc) {
	// p.type_bp_lu[kind] = .primary
	p.type_nud_lu[kind] = nud_fn
}

fn (mut p Parser) register_type_lookups() {
	// Null Denotation (NUD/nud) - "nothing on the left side"
	// Left Denotation (LED/led) - "something on the left side"

	p.register_type_nud(.ident, symbol_type)
}
