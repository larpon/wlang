module parser

// import w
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

// Null Denotation (nud)
// Left Denotation (led)

type StmtFunc = fn (mut Parser) ast.Stmt

type NudFunc = fn (mut Parser) ast.Expr

type LedFunc = fn (mut Parser, ast.Expr, BindingPower) ast.Expr

fn (mut p Parser) register_led(kind token.Kind, bp BindingPower, led_fn LedFunc) {
	p.bp_lu[kind] = bp
	p.led_lu[kind] = led_fn
}

fn (mut p Parser) register_nud(kind token.Kind, bp BindingPower, nud_fn NudFunc) {
	p.bp_lu[kind] = bp
	p.nud_lu[kind] = nud_fn
}

fn (mut p Parser) register_stmt(kind token.Kind, stmt_fn StmtFunc) {
	p.bp_lu[kind] = .default
	p.stmt_lu[kind] = stmt_fn
}

fn (mut p Parser) create_token_lookups() {
	// Assignment
	// led(token.ASSIGNMENT, assignment, parse_assignment_expr)
	// led(token.PLUS_EQUALS, assignment, parse_assignment_expr)
	// led(token.dash_EQUALS, assignment, parse_assignment_expr)
	//
	// Logical
	p.register_led(.and, .logical, binary_expr)
	p.register_led(.or, .logical, binary_expr)
	// p.register_led(.dot_dot, .logical, range_expr)
	//
	// // Relational
	// led(token.LESS, relational, parse_binary_expr)
	// led(token.LESS_EQUALS, relational, parse_binary_expr)
	// led(token.GREATER, relational, parse_binary_expr)
	// led(token.GREATER_EQUALS, relational, parse_binary_expr)
	// led(token.EQUALS, relational, parse_binary_expr)
	// led(token.NOT_EQUALS, relational, parse_binary_expr)
	//
	// Additive & Multiplicitave
	p.register_led(.plus, .additive, binary_expr)
	p.register_led(.dash, .additive, binary_expr)
	p.register_led(.slash, .multiplicative, binary_expr)
	p.register_led(.star, .multiplicative, binary_expr)
	// led(token.PERCENT, multiplicative, parse_binary_expr)
	//
	// Literals & Symbols
	p.register_nud(.number, .primary, primary_expr)
	p.register_nud(.string, .primary, primary_expr)
	p.register_nud(.ident, .primary, primary_expr)
	//
	// // Unary/Prefix
	// nud(token.TYPEOF, unary, parse_prefix_expr)
	// nud(token.DASH, unary, parse_prefix_expr)
	// nud(token.NOT, unary, parse_prefix_expr)
	// nud(token.OPEN_BRACKET, primary, parse_array_literal_expr)
	//
	// // Member / Computed // Call
	// led(token.DOT, member, parse_member_expr)
	// led(token.OPEN_BRACKET, member, parse_member_expr)
	// led(token.OPEN_PAREN, call, parse_call_expr)
	//
	// // Grouping Expr
	// nud(token.OPEN_PAREN, defalt_bp, parse_grouping_expr)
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
	// stmt(token.OPEN_CURLY, parse_block_stmt)
	// stmt(token.LET, parse_var_decl_stmt)
	// stmt(token.CONST, parse_var_decl_stmt)
	// stmt(token.FN, parse_fn_declaration)
	// stmt(token.IF, parse_if_stmt)
	// stmt(token.IMPORT, parse_import_stmt)
	// stmt(token.FOREACH, parse_foreach_stmt)
	// stmt(token.CLASS, parse_class_declaration_stmt)
}
