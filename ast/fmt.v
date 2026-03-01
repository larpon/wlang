// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module ast

import w
import w.token
import w.types

pub struct Comment {
pub mut:
	pos w.Pos
	tok token.Token
}

pub struct Fmt {
mut:
	indent     int    = -1
	indent_str string = ' '.repeat(2)
}

pub fn Fmt.format(code_ast AST) string {
	mut f := Fmt{}
	return f.format(code_ast)
}

pub fn (mut f Fmt) format(code_ast AST) string {
	mut s := ''
	for stmt in code_ast.body {
		s += f.walk(stmt)
	}
	return s.trim_right('\n')
}

pub fn (mut f Fmt) indents() string {
	return f.indent_str.repeat(f.indent)
}

pub fn (mut f Fmt) walk(stmt Stmt) string {
	mut indents := f.indents()
	mut s := ''
	match stmt {
		BlockStmt {
			f.indent++
			if f.indent > 0 && stmt.is_scoped {
				s += '${indents}{\n'
			}
			for st in stmt.body {
				s += f.walk(st)
			}
			if stmt.body.len == 0 {
				s = s.trim_right('\n')
			}
			f.indent--
			indents = f.indents()
			if f.indent >= 0 && stmt.is_scoped {
				s += '${indents}}\n'
			}
			// if f.indent == 0 {
			// 	s += '\n'
			// }
		}
		DeclStmt {
			assign := if stmt.hints.has(.const) { '::' } else { ':=' }
			expr := f.expr(stmt.value)
			s += '${indents}${stmt.ident} ${assign} ${expr}\n'
		}
		AssertStmt {
			expr := f.expr(stmt.expr)
			s += '${indents}assert ${expr}\n'
		}
		PrintStmt {
			expr := f.expr(stmt.expr)
			s += '${indents}println(${expr})\n'
		}
		ForStmt {
			if stmt.style == .for_in_range {
				if cnd := stmt.cond {
					if inc := stmt.incr {
						body := ' ${f.walk(stmt.body).trim(' ')}'
						s += '${indents}for ${stmt.ident} in ${f.expr(cnd)}..${f.expr(inc)}${body}'
					}
				}
			} else {
				mut init := ''
				if nit := stmt.init {
					init = ' ${f.walk(nit).trim('\n ')};'
				}
				mut cond := ''
				if cnd := stmt.cond {
					cond = ' ${f.expr(cnd).trim('\n ')};'
				}
				mut incr := ''
				if inc := stmt.incr {
					incr = ' ${f.expr(inc).trim('\n ')}'
				}
				body := ' ${f.walk(stmt.body).trim(' ')}'
				s += '${indents}for${init}${cond}${incr}${body}'
			}
		}
		ExprStmt {
			s += '${indents}${f.expr(stmt.expr)}\n'
		}
		ReturnStmt {
			mut expr := ''
			if e := stmt.expr {
				expr = ' ' + f.expr(e)
			}
			s += '${indents}return${expr}\n'
		}
		IfStmt {
			body := f.walk(stmt.body)
			s += '${indents}if ${f.expr(stmt.cond)} ${body}'
			for el in stmt.elseif {
				el_body := f.walk(el.body)
				s = s.trim_right('\n') + '${indents} else if ${f.expr(el.cond)} ${el_body}'
			}
			if els := stmt.else {
				s = s.trim_right('\n') + '${indents} else ${f.walk(els)}'
			}
		}
		BreakStmt {
			s += '${indents}break\n'
		}
		ContinueStmt {
			s += '${indents}continue\n'
		}
		StructDeclStmt {
			mut fields := ''
			f.indent++
			indents = f.indents()
			for field in stmt.fields {
				fields += '${indents}${field.ident} ${f.type(field.type)}\n'
			}
			f.indent--
			indents = f.indents()
			s += '${indents}struct ${stmt.ident} {\n${fields}}\n'
			// if f.indent == 0 {
			// 	s += '\n'
			// }
		}
		ErrorStmt {
			s += '${indents} // Error: ${stmt.value.text.replace('\n', ' ')}\n'
		}
		SemicolonStmt {
			s += ';'
		}
		CompTimeStmt {
			s += '${indents}\$${stmt.ident} ${f.walk(stmt.stmt)}}\n'
		}
		ImportStmt {
			mut src := f.expr(stmt.source)
			s += '${indents}\$import ${src} as ${stmt.alias}\n'
		}
		// Comment {
		// 	s += '${stmt.tok.lexeme}\n'
		// }
	}
	return s
}

pub fn (mut f Fmt) expr(expr Expr) string {
	return match expr {
		NilExpr {
			'nil'
		}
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
			mut delim := "'"
			if expr.value.contains(delim) {
				delim = '"'
			}
			'${delim}${expr.value}${delim}'
		}
		StructInitExpr {
			ident := expr.type_ident
			mut exprs := ''
			for kv_pairs in expr.fields {
				exprs += '${f.expr(kv_pairs.key)}: ${f.expr(kv_pairs.value)}\n'
			}
			// NOTE: methods are separate FnExpr, so no need to format them here.
			exprs = exprs.trim_right('\n')
			'${ident}{${exprs}}'
		}
		ArrayInitExpr {
			// TODO: type  Type
			// init  Expr
			// cap   Expr
			// len   Expr
			mut exprs := ''
			for e in expr.exprs {
				exprs += '${f.expr(e)}, '
			}
			exprs = exprs.trim_right(', ')
			'[${exprs}]'
		}
		MapInitExpr {
			// TODO: type  Type
			// init  Expr
			// cap   Expr
			// len   Expr
			mut exprs := ''
			for kv_pairs in expr.kv_exprs {
				exprs += '${f.expr(kv_pairs.key)}: ${f.expr(kv_pairs.value)}\n'
			}
			exprs = exprs.trim_right('\n')
			'#{${exprs}}'
		}
		IdentExpr {
			'${expr.value}'
		}
		InfixExpr {
			'${f.expr(expr.left)} ${expr.operator.lexeme} ${f.expr(expr.right)}'
		}
		PrefixExpr {
			'${expr.operator.lexeme} ${f.expr(expr.right)}'
		}
		AssignExpr {
			'${f.expr(expr.left)} ${expr.operator.lexeme} ${f.expr(expr.right)}'
		}
		CallExpr {
			mut args := '('
			for a in expr.args {
				args += '${f.expr(a)}, '
			}
			args = args.trim_right(', ') + ')'
			'${f.expr(expr.callee)}${args}'
		}
		IndexExpr {
			'${f.expr(expr.left)}[${f.expr(expr.index)}]'
		}
		FnExpr {
			mut receiver := ''
			if recv := expr.receiver() {
				receiver = '(${recv.ident} ${recv.type.ident()}) '
			}

			type := if return_type := expr.return_type {
				'${f.type(return_type)}'
			} else {
				''
			}

			ident := if expr.ident != '' { ' ' + expr.ident } else { '' }
			mut captures := if expr.captures.len > 0 { ' [' } else { '' }
			for c in expr.captures {
				captures += '${c}, '
			}
			captures = captures.trim_right(', ')
			captures += if expr.captures.len > 0 { ']' } else { '' }
			mut params := '('
			for p in expr.params {
				params += '${p.ident} ${f.type(p.type)}, '
			}
			params = params.trim_right(' ,') + ')'
			body := '${f.walk(expr.body).trim_right('\n')}'
			'fn ${receiver}${captures}${ident}${params} ${type}${body}'
		}
		MemberExpr {
			'${f.expr(expr.left)}.${expr.ident}'
		}
		GroupExpr {
			'(${f.expr(expr.expr)})'
		}
		ErrorExpr {
			'/* Error: ${expr.value.text.replace('\n', ' ')} */'
		}
		CompTimeExpr {
			'$${expr.ident} ${f.expr(expr.expr)}'
		}
		// Comment {
		// 	'${expr.tok.lexeme}'
		// }
	}
}

pub fn (mut f Fmt) type(type types.Type) string {
	return match type {
		types.Primitive {
			f.w_type(type.type)
		}
		types.Struct {
			'${type.ident}'
		}
		types.FnType {
			type.ident()
			// mut params := ''
			// for p in type.params {
			// 	// ident / type
			// 	params += '${f.w_type(p.type)}, ' //.trim_left(' ')
			// }
			// params = params.trim_right(' ,')
			//
			// 'fn (${params}) ${f.type(type.ret)}'.trim_right(' ')
		}
		else {
			'${type} not implemented'
		}
	}
}

pub fn (mut f Fmt) w_type(type w.Type) string {
	return match type {
		.void {
			''
		}
		else {
			'${type}'
		}
	}
}
