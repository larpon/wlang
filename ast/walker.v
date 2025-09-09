module ast

import w

// pub type Stmt = ErrorStmt
// 	| AssertStmt
// 	| PrintStmt
// 	| BlockStmt
// 	| ExprStmt
// 	| DeclStmt
// 	| IfStmt
// 	| ForStmt
// 	| BreakStmt
// 	| ContinueStmt
// 	| ReturnStmt
// 	| FnDeclStmt
// 	| StructDeclStmt

// pub type Expr = ErrorExpr
// 	| BoolLitExpr
// 	| FloatLitExpr
// 	| IntegerLitExpr
// 	| StringExpr
// 	| IdentExpr
// 	| BinaryExpr
// 	| PrefixExpr
// 	| AssignExpr
// 	| CallExpr
// 	| MemberExpr
// 	| FnExpr

pub struct Walker {
mut:
	indent     int    = -1
	indent_str string = '  '
}

pub fn (mut vv Walker) to_code(stmt Stmt) string {
	return vv.walk(stmt).trim_right('\n')
}

pub fn (mut vv Walker) walk(stmt Stmt) string {
	mut indenting := vv.indent_str.repeat(vv.indent)
	mut s := ''
	match stmt {
		BlockStmt {
			// println('${indenting}// ${stmt.pos}')
			vv.indent++
			if vv.indent > 0 {
				s += '${indenting}{\n'
			}
			for st in stmt.body {
				// nl := if i == 1 { '' } else { '\n' }
				s += vv.walk(st)
			}
			vv.indent--
			indenting = vv.indent_str.repeat(vv.indent)
			if vv.indent >= 0 {
				s += '${indenting}}\n'
			}
		}
		DeclStmt {
			assign := if stmt.is_const { '::' } else { ':=' }
			expr := vv.expr(stmt.value)
			s += '${indenting}${stmt.ident} ${assign} ${expr}\n'
		}
		AssertStmt {
			expr := vv.expr(stmt.expr)
			s += '${indenting}assert ${expr}\n'
		}
		PrintStmt {
			expr := vv.expr(stmt.expr)
			s += '${indenting}println(${expr})\n'
		}
		FnDeclStmt {
			// ident    string
			// receiver ?Receiver
			// captures []string
			// params   []FnParameter
			// body     ?Stmt
			// type     Type

			mut receiver := ''
			if recv := stmt.receiver {
				receiver = '(${recv.ident} ${recv.name}) '
			}
			mut body := ''
			if b := stmt.body {
				body = '${vv.walk(b)}\n'
			}
			mut params := ''
			for p in stmt.params {
				// ident / type
				params += '${p.ident} ${vv.type(p.type)}, '
			}
			params = params.trim_right(' ,')
			mut type := ''
			type = '${vv.type(stmt.type)}'

			s += '${indenting}fn ${receiver}${stmt.ident}(${params}) ${type}${body}'
		}
		ForStmt {
			mut init := ''
			if nit := stmt.init {
				init = ' ${vv.walk(nit).trim('\n ')};'
			}
			mut cond := ''
			if cnd := stmt.cond {
				cond = ' ${vv.expr(cnd).trim('\n ')};'
			}
			mut incr := ''
			if inc := stmt.incr {
				incr = ' ${vv.expr(inc).trim('\n ')}'
			}
			body := ' ${vv.walk(stmt.body).trim(' ')}'
			s += '${indenting}for${init}${cond}${incr}${body}'
		}
		ExprStmt {
			s += '${indenting}${vv.expr(stmt.expr)}\n'
		}
		ReturnStmt {
			mut expr := ''
			if e := stmt.expr {
				expr = ' ' + vv.expr(e)
			}
			s += '${indenting}return${expr}\n'
		}
		IfStmt {
			body := vv.walk(stmt.body)
			s += 'if ${vv.expr(stmt.cond)} ${body}'
			for el in stmt.elseif {
				el_body := vv.walk(stmt.body)
				s = s.trim_right('\n') + ' else if ${vv.expr(el.cond)} ${el_body}'
			}
			if els := stmt.else {
				s = s.trim_right('\n') + ' else ${vv.walk(els)}'
			}
		}
		BreakStmt {
			s += 'break\n'
		}
		ContinueStmt {
			s += 'continue\n'
		}
		StructDeclStmt {
			mut fields := ''
			vv.indent++
			indenting = vv.indent_str.repeat(vv.indent)
			for f in stmt.fields {
				fields += '${indenting}${f.ident} ${vv.type(f.type)}\n'
			}
			vv.indent--
			indenting = vv.indent_str.repeat(vv.indent)
			s += '${indenting}struct ${stmt.ident} {\n${fields}}\n\n'
		}
		else {
			s += '${stmt} not implemented\n'
		}
	}
	return s
}

pub fn (mut vv Walker) expr(expr Expr) string {
	// indenting := vv.indent_str.repeat(vv.indent)
	return match expr {
		BoolLitExpr {
			'${expr.value}'
		}
		IntegerLitExpr {
			'${expr.value}'
		}
		FloatLitExpr {
			'${expr.value}'
		}
		StringExpr {
			'${expr.delim}${expr.value}${expr.delim}'
		}
		IdentExpr {
			'${expr.value}'
		}
		BinaryExpr {
			'${vv.expr(expr.left)} ${expr.operator.lexeme} ${vv.expr(expr.right)}'
		}
		AssignExpr {
			'${vv.expr(expr.left)} ${expr.operator.lexeme} ${vv.expr(expr.right)}'
		}
		CallExpr {
			mut args := '('
			for a in expr.args {
				args += '${vv.expr(a)}, '
			}
			args = args.trim_right(', ') + ')'
			'${vv.expr(expr.callee)}${args}\n'
		}
		FnExpr {
			ident := if expr.ident != '<anon fn>' { ' ' + expr.ident } else { '' }
			mut captures := if expr.captures.len > 0 { ' [' } else { '' }
			for c in expr.captures {
				captures += '${c}, '
			}
			captures = captures.trim_right(', ')
			captures += if expr.captures.len > 0 { ']' } else { '' }
			mut params := '('
			for p in expr.params {
				// ident / type
				params += '${p.ident} ${vv.type(p.type)}, '
			}
			params = params.trim_right(' ,') + ')'
			mut body := ''
			if b := expr.body {
				body = '${vv.walk(b).trim_right('\n')}'
			}
			'fn${captures}${ident}${params}${body}'
		}
		MemberExpr {
			'${vv.expr(expr.left)}.${expr.ident}'
		}
		else {
			'${expr} not implemented'
		}
	}
}

pub fn (mut vv Walker) type(type Type) string {
	return match type {
		PrimitiveType {
			vv.w_type(type.type)
		}
		FnType {
			mut params := ''
			for p in type.params {
				// ident / type
				params += '${vv.w_type(p.type)}, ' //.trim_left(' ')
			}
			params = params.trim_right(' ,')

			'fn (${params}) ${vv.type(type.ret)}'.trim_right(' ')
		}
		else {
			'${type} not implemented'
		}
	}
}

pub fn (mut vv Walker) w_type(type w.Type) string {
	return match type {
		.void {
			''
		}
		else {
			'${type}'
		}
	}
}
