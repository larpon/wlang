module parser

import w
import w.ast
import w.token

pub fn (mut p Parser) stmt() ast.Stmt {
	tok := p.cur()

	match tok.kind {
		.key_assert {
			return p.assert_stmt()
		}
		.ident {
			peek_kind := p.peek(1).kind
			// dump(peek_kind)
			// ident := / ::
			if peek_kind in [.decl_assign, .colon_colon] {
				return p.decl_stmt()
			} else if tok.lexeme in w.print_identifiers {
				return p.print_stmt()
			}
		}
		.lcbr {
			return p.block_stmt()
		}
		.semicolon {
			return p.semicolon_stmt()
		}
		.key_if {
			return p.if_stmt()
		}
		.key_fn {
			return p.fn_decl_stmt()
		}
		.key_struct {
			return p.struct_decl_stmt()
		}
		.key_for {
			return p.for_stmt()
		}
		.key_break {
			return p.break_stmt()
		}
		.key_continue {
			return p.continue_stmt()
		}
		.key_return {
			return p.return_stmt()
		}
		// p.import_stmt(token.IMPORT)
		else {}
	}

	// If nothing found above it must be an expression statement
	expr := p.expr(.lowest)
	return ast.ExprStmt{
		pos:  tok.pos()
		expr: expr
	}
}

// block_stmt parses code like `{ ... }`.
pub fn (mut p Parser) block_stmt() ast.Stmt {
	start_pos := p.cur().pos()
	p.expect(.lcbr) or {
		return p.error_stmt('(${@FILE_LINE}) error parsing start of block statement ${err.msg()}',
			pos: start_pos
		)
	}
	// Empty body
	if p.match(.rcbr) {
		return ast.BlockStmt{
			pos: start_pos
		}
	}
	mut body := []ast.Stmt{}
	for !p.done() {
		body << p.stmt()
		if p.match(.rcbr) {
			return ast.BlockStmt{
				pos:  start_pos
				body: body
			}
		}
	}
	return p.error_stmt('(${@FILE_LINE}) could not find end of block statement', pos: start_pos)
}

// decl_stmt parses `x :: ` or `x := `
pub fn (mut p Parser) decl_stmt() ast.Stmt {
	ident := p.cur()
	p.expect(.ident) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse declaration statement ${err.msg()}',
			pos: ident.pos()
		)
	}
	tok_assign := p.cur()
	p.expect_any(.assign, .decl_assign, .colon_colon) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse declaration statement ${err.msg()}',
			pos: tok_assign.pos()
		)
	}
	is_const := tok_assign.kind == .colon_colon

	value := p.expr(.lowest)

	// TODO: move to a checker step...
	if e := value.lookup_ident(ident.lexeme) {
		// a := a
		if e is ast.IdentExpr {
			return p.error_stmt('(${@FILE_LINE}) can not declare "${ident.lexeme}" since it contains itself as a value',
				pos: ident.pos().extend(e.pos)
			)
		}
	}

	type := p.type_from_expr(value)

	return ast.DeclStmt{
		pos:      ident.pos()
		ident:    ident.lexeme
		value:    value
		type:     type
		is_const: is_const
	}
}

// assert_stmt parses `assert <expr>, <expr>`
pub fn (mut p Parser) assert_stmt() ast.Stmt {
	start_pos := p.cur().pos()
	p.expect(.key_assert) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse assert statement ${err.msg()}',
			pos: start_pos
		)
	}
	expr := p.expr(.lowest)
	return ast.AssertStmt{
		pos:  start_pos
		expr: expr
	}
}

// print_stmt parses `(e)print(ln)(<expr>)`
pub fn (mut p Parser) print_stmt() ast.Stmt {
	tok := p.cur()
	start_pos := tok.pos()
	if tok.lexeme !in w.print_identifiers {
		return p.error_stmt('(${@FILE_LINE}) encountered unsupported print statement',
			pos: start_pos
		)
	}
	p.expect(.ident) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse print statement ${err.msg()}',
			pos: start_pos
		)
	}
	expr := p.grouping() as ast.GroupExpr
	return ast.PrintStmt{
		pos:  start_pos
		expr: expr.expr
	}
}

// if_stmt parses `if <expr> <{block stmt}>`
pub fn (mut p Parser) if_stmt() ast.Stmt {
	start_pos := p.cur().pos()
	p.expect(.key_if) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse if statement ${err.msg()}',
			pos: start_pos
		)
	}
	condition := p.expr(.lowest)

	body_stmt := p.block_stmt()

	mut elseif := []ast.ElseIf{}
	for !p.done() && p.cur().kind == .key_else && p.peek(1).kind == .key_if {
		elseif_pos := p.cur().pos()
		p.expect(.key_else) or {
			return p.error_stmt('(${@FILE_LINE}) could not parse else in else if statement ${err.msg()}',
				pos: elseif_pos
			)
		}
		p.expect(.key_if) or {
			return p.error_stmt('(${@FILE_LINE}) could not parse if in else if statement ${err.msg()}',
				pos: p.cur().pos()
			)
		}

		elseif_condition := p.expr(.lowest)
		elseif_body := p.block_stmt()

		elseif << ast.ElseIf{
			pos:  elseif_pos
			cond: elseif_condition
			body: elseif_body
		}
	}

	mut else_stmt := ?ast.Stmt(none)
	if p.match(.key_else) {
		else_stmt = p.block_stmt()
	}

	return ast.IfStmt{
		pos:    start_pos
		cond:   condition
		body:   body_stmt
		elseif: elseif
		else:   else_stmt
	}
}

// for_stmt parses `for (<expr>); (<expr>); (<expr>) <{block stmt}>`
pub fn (mut p Parser) for_stmt() ast.Stmt {
	mut pos := p.cur().pos()
	start_pos := pos
	p.expect(.key_for) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse for statement ${err.msg()}', pos: pos)
	}

	// infinite loop
	if p.cur().kind == .lcbr {
		body_stmt := p.block_stmt()
		return ast.ForStmt{
			pos:  start_pos
			init: ast.ExprStmt{
				pos:  start_pos
				expr: ast.BoolLitExpr{
					pos:   start_pos
					value: true
				}
			}
			cond: none
			incr: none
			body: body_stmt
		}
	}

	ignored_semi := p.ignore.contains(.semicolon)
	if ignored_semi {
		p.ignore.delete(p.ignore.index(.semicolon))
	}

	init := p.stmt()
	pos = p.cur().pos()
	p.expect(.semicolon) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse for statement *initializer* expression ${err.msg()}',
			pos: pos
		)
	}
	cond := p.expr(.lowest)
	pos = p.cur().pos()
	p.expect(.semicolon) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse for statement *condition* expression ${err.msg()}',
			pos: pos
		)
	}
	if ignored_semi {
		p.ignore << .semicolon
	}

	incr := p.expr(.lowest)
	// pos = p.cur().pos()

	body_stmt := p.block_stmt()

	return ast.ForStmt{
		pos:  start_pos
		init: init
		cond: cond
		incr: incr
		body: body_stmt
	}
}

pub fn (mut p Parser) break_stmt() ast.Stmt {
	mut pos := p.cur().pos()
	p.expect(.key_break) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse break statement ${err.msg()}', pos: pos)
	}
	return ast.BreakStmt{
		pos: pos
	}
}

pub fn (mut p Parser) continue_stmt() ast.Stmt {
	mut pos := p.cur().pos()
	p.expect(.key_continue) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse continue statement ${err.msg()}',
			pos: pos
		)
	}
	return ast.ContinueStmt{
		pos: pos
	}
}

pub fn (mut p Parser) return_stmt() ast.Stmt {
	mut pos := p.cur().pos()
	p.expect(.key_return) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse continue statement ${err.msg()}',
			pos: pos
		)
	}
	mut expr := ?ast.Expr(none)
	if p.cur().kind != .rcbr {
		expr = p.expr(.lowest)
	}

	return ast.ReturnStmt{
		pos:  pos
		expr: expr
	}
}

// fn_decl_stmt parses code like `fn <ident>(<parameter,>?) <{block stmt}>`
pub fn (mut p Parser) fn_decl_stmt() ast.Stmt {
	return fn_decl_stmt(mut p)
}

// fn_decl_stmt parses code like `fn <(s Type)> <ident>(<parameter,>?) <{block stmt}>`
pub fn fn_decl_stmt(mut p Parser) ast.Stmt {
	start_pos := p.cur().pos()
	p.expect(.key_fn) or {
		return p.error_stmt('(${@FILE_LINE}) error parsing start of function declaration statement ${err.msg()}',
			pos: start_pos
		)
	}

	mut captures := []string{}
	mut is_method := false
	mut receiver_name := token.make(.error, '', start_pos)
	mut receiver_type := token.make(.error, '', start_pos)
	// NOTE: done like this to solve parsing anon functions looking like this: `fn (a type) <type> {}`
	if p.cur().kind == .lpar && p.peek(1).kind == .ident && p.peek(2).kind == .ident
		&& p.peek(2).lexeme.starts_with_capital() {
		p.expect(.lpar) or {
			return p.error_stmt('(${@FILE_LINE}) error parsing receiver name of method declaration statement ${err.msg()}',
				pos: p.cur().pos()
			)
		}

		// receiver for method
		receiver_name = p.cur()
		p.expect(.ident) or {
			return p.error_stmt('(${@FILE_LINE}) error parsing receiver name of method declaration statement ${err.msg()}',
				pos: p.cur().pos()
			)
		}
		receiver_type = p.cur()
		p.expect(.ident) or {
			return p.error_stmt('(${@FILE_LINE}) error parsing receiver type of method declaration statement ${err.msg()}',
				pos: p.cur().pos()
			)
		}

		p.expect(.rpar) or {
			return p.error_stmt('(${@FILE_LINE}) no ")" found at end of method declaration statement ${err.msg()}',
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
					return p.error_stmt('(${@FILE_LINE}) no identifier found in capture list for function declaration statement ${err.msg()}',
						pos: p.cur().pos()
					)
				}
				captures << capture_ident.lexeme
				// TODO: limit amount of arguments!?
				if p.match(.comma) {
					continue
				}
				break
			}
			p.expect(.rsbr) or {
				return p.error_stmt('(${@FILE_LINE}) no "]" found at end of capture list for function declaration statement ${err.msg()}',
					pos: p.cur().pos()
				)
			}
		}
	}

	ident := if p.match(.ident) {
		p.peek(-1).lexeme
	} else {
		''
	}

	// ident := p.cur().lexeme
	// p.expect(.ident) or {
	// 	m_or_f := if is_method { 'method' } else { 'function' }
	// 	return p.error_stmt('(${@FILE_LINE}) expecting name ident in ${m_or_f} declaration statement ${err.msg()}',
	// 		pos: p.cur().pos()
	// 	)
	// }

	p.expect(.lpar) or {
		return p.error_stmt('(${@FILE_LINE}) no "(" found in function declaration statement ${err.msg()}',
			pos: p.cur().pos()
		)
	}
	mut parameters := []ast.FnParameter{}

	for !p.done() && p.cur().kind != .rpar {
		param_ident := p.cur()
		p.expect(.ident) or {
			return p.error_stmt('(${@FILE_LINE}) no identifier found in function parameters declaration statement ${err.msg()}',
				pos: p.cur().pos()
			)
		}

		type := p.type()
		parameter := ast.FnParameter{
			pos:   param_ident.pos()
			ident: param_ident.lexeme
			type:  type
		}
		// dump(parameter)
		parameters << parameter
		// TODO: limit amount of arguments!?
		if p.match(.comma) {
			continue
		}
		break
	}

	p.expect(.rpar) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse end of call expression ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	return_pos := p.cur().pos()
	mut return_type := ast.Type(ast.Type.primitive(.void))
	if p.cur().kind in [.ident, .key_fn] {
		return_type = p.type()
	}
	// NOTE: for now there's always a function body
	mut wrapped_body := ?ast.Stmt(none)
	body := p.block_stmt()
	if body is ast.ErrorStmt {
		return body
	}

	mut receiver := ?ast.Receiver(none)
	if is_method {
		receiver = ast.Receiver{
			name:  receiver_name.lexeme
			ident: receiver_type.lexeme
		}
	}

	// TODO: should be checker errors
	w_return_type := return_type.w()
	// dump(body)
	body_block := body as ast.BlockStmt
	if body_block.body.len > 0 {
		last_stmt := body_block.body.last()
		if last_stmt is ast.ReturnStmt {
			// dump(last_stmt)
			if _ := last_stmt.expr {
				// if last_stmt_expr := last_stmt.expr {
				// TODO: missing functionality for looking up the type of identifiers...
				// dump(p.type_from_expr(last_stmt_expr))
				// w_return_expr_type := p.type_from_expr(last_stmt_expr).w()
				// if w_return_type != w_return_expr_type {
				// 	return p.error_stmt('(${@FILE_LINE}) function "${ident}" should return "${w_return_type}", not "${w_return_expr_type}"',
				// 		pos:     last_stmt.pos
				// 		details: w.Details{
				// 			text: 'Function "${ident}" has a return type of ${w_return_type}'
				// 		}
				// 	)
				// }
			} else {
				if w_return_type != .void {
					return p.error_stmt('(${@FILE_LINE}) function "${ident}" should not return anything',
						pos: last_stmt.pos
					)
				}
			}
		} else {
			if w_return_type != .void {
				return p.error_stmt('(${@FILE_LINE}) function "${ident}" should return "${w_return_type}"',
					pos: last_stmt.pos
				)
			}
		}
	} else {
		// No return statement but return type
		if w_return_type != .void {
			return p.error_stmt('(${@FILE_LINE}) function "${ident}" does not have a body so it can not return "${w_return_type}"',
				pos: return_pos
			)
		}
	}
	wrapped_body = body
	return ast.FnDeclStmt{
		pos:         start_pos
		ident:       ident
		receiver:    receiver
		captures:    captures
		params:      parameters
		body:        wrapped_body
		return_type: return_type
	}
}

// struct_decl_stmt parses `struct Name <{fields}>`
pub fn (mut p Parser) struct_decl_stmt() ast.Stmt {
	start_pos := p.cur().pos()
	p.expect(.key_struct) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse struct declaration statement ${err.msg()}',
			pos: start_pos
		)
	}

	mut ident := '<anon struct>'
	if p.match(.ident) {
		ident = p.peek(-1).lexeme
		p.register_type(ident, .struct)
	}

	p.expect(.lcbr) or {
		return p.error_stmt('(${@FILE_LINE}) error parsing start of struct declaration statement body ${err.msg()}',
			pos: p.cur().pos()
		)
	}
	// Empty body
	if p.match(.rcbr) {
		return ast.StructDeclStmt{
			pos:   start_pos
			ident: ident
		}
	}
	mut fields := []ast.StructField{}
	for !p.done() {
		fields << p.struct_decl_field() or {
			return p.error_stmt('(${@FILE_LINE}) could not parse struct field declaration ${err.msg()}',
				pos: p.cur().pos()
			)
		}
		if p.match(.rcbr) {
			return ast.StructDeclStmt{
				pos:    start_pos
				ident:  ident
				fields: fields
			}
		}
	}
	return p.error_stmt('(${@FILE_LINE}) could not find end of struct declaration statement body',
		pos: start_pos
	)
}

pub fn (mut p Parser) struct_decl_field() !ast.StructField {
	mut cur := p.cur()
	start_pos := cur.pos()
	p.expect(.ident) or { return error('(${@FILE_LINE}) ${err.msg()}') }
	type := p.type()
	return ast.StructField{
		pos:   start_pos
		ident: cur.lexeme
		type:  type
	}
}

pub fn (mut p Parser) semicolon_stmt() ast.Stmt {
	pos := p.cur().pos()
	p.expect(.semicolon) or { return p.error_stmt('(${@FILE_LINE}) ${err.msg()}', pos: pos) }
	return ast.SemicolonStmt{
		pos: pos
	}
}
