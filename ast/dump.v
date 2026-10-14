// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module ast

fn istr(depth int) string {
	return '    '.repeat(depth)
}

pub fn (a &AST) dump() {
	eprintln('AST{')
	eprintln('    scope_id: \'${a.scope_id}\'')
	eprintln('    type: ${a.type}')
	eprintln('    body: [')
	for id in a.body {
		a.dump_stmt(id, 2, '')
	}
	eprintln('    ]')
	eprintln('}')
}

// dump_stmt prints stmt `id` at `depth` indentation, with an optional `label` prefix
// (e.g. 'body: ') so parent nodes can show "    body: BlockStmt{" on one line.
fn (a &AST) dump_stmt(id StmtId, depth int, label string) {
	ind := istr(depth)
	if id == c_nothing {
		eprintln('${ind}${label}<nothing>')
		return
	}
	stmt := a.stmt(id)
	match stmt {
		ErrorStmt {
			eprintln('${ind}${label}ErrorStmt{')
			eprintln('${ind}    value: \'${stmt.value.text}\'')
			eprintln('${ind}}')
		}
		AssertStmt {
			eprintln('${ind}${label}AssertStmt{')
			a.dump_expr(stmt.expr, depth + 1, 'expr: ')
			eprintln('${ind}}')
		}
		PrintStmt {
			eprintln('${ind}${label}PrintStmt{')
			eprintln('${ind}  kind: ${stmt.kind}')
			a.dump_expr(stmt.expr, depth + 1, 'expr: ')
			eprintln('${ind}}')
		}
		BlockStmt {
			eprintln('${ind}${label}BlockStmt{')
			for child_id in stmt.body {
				a.dump_stmt(child_id, depth + 1, '')
			}
			eprintln('${ind}}')
		}
		ExprStmt {
			eprintln('${ind}${label}ExprStmt{')
			a.dump_expr(stmt.expr, depth + 1, 'expr: ')
			eprintln('${ind}}')
		}
		DeclStmt {
			op := if stmt.hints.has(.const) { '::' } else { ':=' }
			eprintln('${ind}${label}DeclStmt{')
			eprintln('${ind}    op: \'${op}\'')
			eprintln('${ind}    ident: \'${stmt.ident}\'')
			if foreign := stmt.foreign.get() {
				eprintln('${ind}    foreign: \$foreign ${foreign.lib} \'${foreign.symbol}\'')
			} else {
				a.dump_expr(stmt.value, depth + 1, 'value: ')
			}
			eprintln('${ind}}')
		}
		ForStmt {
			match stmt.style {
				.for {
					eprintln('${ind}${label}ForStmt{')
					eprintln('${ind}    style: for')
					if stmt.init != c_nothing {
						a.dump_stmt(stmt.init, depth + 1, 'init: ')
					}
					if stmt.cond != c_nothing {
						a.dump_expr(stmt.cond, depth + 1, 'cond: ')
					}
					if stmt.incr != c_nothing {
						a.dump_expr(stmt.incr, depth + 1, 'incr: ')
					}
				}
				.while {
					eprintln('${ind}${label}ForStmt{')
					eprintln('${ind}    style: while')
					if stmt.cond != c_nothing {
						a.dump_expr(stmt.cond, depth + 1, 'cond: ')
					}
				}
				.for_in_range {
					eprintln('${ind}${label}ForStmt{')
					eprintln('${ind}    style: for_in_range')
					eprintln('${ind}    ident: \'${stmt.ident}\'')
					if stmt.cond != c_nothing {
						a.dump_expr(stmt.cond, depth + 1, 'start: ')
					}
					if stmt.incr != c_nothing {
						a.dump_expr(stmt.incr, depth + 1, 'end: ')
					}
				}
				.for_in_array {
					eprintln('${ind}${label}ForStmt{')
					eprintln('${ind}    style: for_in_array')
					if stmt.key_ident != '' {
						eprintln('${ind}    key_ident: \'${stmt.key_ident}\'')
					}
					eprintln('${ind}    ident: \'${stmt.ident}\'')
					if stmt.cond != c_nothing {
						a.dump_expr(stmt.cond, depth + 1, 'iterable: ')
					}
				}
			}
			a.dump_stmt(stmt.body, depth + 1, 'body: ')
			eprintln('${ind}}')
		}
		BreakStmt {
			eprintln('${ind}${label}BreakStmt{${stmt.label}}')
		}
		ContinueStmt {
			eprintln('${ind}${label}ContinueStmt{${stmt.label}}')
		}
		ReturnStmt {
			eprintln('${ind}${label}ReturnStmt{')
			if stmt.expr != c_nothing {
				a.dump_expr(stmt.expr, depth + 1, 'expr: ')
			}
			eprintln('${ind}}')
		}
		UnionOrStructDeclStmt {
			eprintln('${ind}${label}UnionOrStructDeclStmt{')
			eprintln('${ind}    ident: \'${stmt.ident}\'')
			for field in stmt.fields {
				eprintln('${ind}    StructField{')
				eprintln('${ind}        ident: \'${field.ident}\'')
				eprintln('${ind}        type: \'${field.type.ident()}\'')
				if field.default != c_nothing {
					a.dump_expr(field.default, depth + 2, 'default: ')
				}
				eprintln('${ind}    }')
			}
			eprintln('${ind}}')
		}
		EnumDeclStmt {
			eprintln('${ind}${label}EnumDeclStmt{')
			eprintln('${ind}    ident: \'${stmt.ident}\'')
			eprintln('${ind}    as_type: \'${stmt.as_type}\'')
			for field in stmt.fields {
				eprintln('${ind}    EnumField{')
				eprintln('${ind}        ident: \'${field.ident}\'')
				if field.value != c_nothing {
					a.dump_expr(field.value, depth + 2, 'value: ')
				}
				eprintln('${ind}    }')
			}
			eprintln('${ind}}')
		}
		AliasDeclStmt {
			eprintln('${ind}${label}AliasDeclStmt{')
			eprintln('${ind}    ident: \'${stmt.ident}\'')
			eprintln('${ind}    target_type: \'${stmt.target_type.ident()}\'')
			eprintln('${ind}}')
		}
		SemicolonStmt {
			eprintln('${ind}${label}SemicolonStmt{}')
		}
		CBlockStmt {
			eprintln('${ind}${label}CBlockStmt{ lib: \'${stmt.lib}\', lines: ${stmt.lines} }')
		}
		CompTimeStmt {
			eprintln('${ind}${label}CompTimeStmt{')
			eprintln('${ind}    ident: \$${stmt.ident}')
			a.dump_stmt(stmt.stmt, depth + 1, 'stmt: ')
			eprintln('${ind}}')
		}
		ImportStmt {
			eprintln('${ind}${label}ImportStmt{')
			eprintln('${ind}    alias: \'${stmt.alias}\'')
			eprintln('${ind}    source: ${stmt.source_string()}')
			eprintln('${ind}}')
		}
		ContextPushStmt {
			eprintln('${ind}${label}ContextPushStmt{')
			a.dump_stmt(stmt.body, depth + 1, 'body: ')
			eprintln('${ind}}')
		}
		DeferStmt {
			eprintln('${ind}${label}DeferStmt{')
			eprintln('${ind}    mode: .${stmt.mode}')
			a.dump_stmt(stmt.body, depth + 1, 'body: ')
			eprintln('${ind}}')
		}
		MarkStmt {
			eprintln('${ind}${label}MarkStmt{ kind: .${stmt.kind} }')
		}
	}
}

// dump_expr prints expr `id` at `depth` indentation, with an optional `label` prefix.
fn (a &AST) dump_expr(id ExprId, depth int, label string) {
	ind := istr(depth)
	if id == c_nothing {
		eprintln('${ind}${label}<nothing>')
		return
	}
	expr := a.expr(id)
	match expr {
		ErrorExpr {
			eprintln('${ind}${label}ErrorExpr{')
			eprintln('${ind}    value: \'${expr.value.text}\'')
			eprintln('${ind}}')
		}
		NilExpr {
			eprintln('${ind}${label}NilExpr{}')
		}
		BasicLitExpr {
			eprintln('${ind}${label}BasicLitExpr{')
			eprintln('${ind}    kind:  ${expr.kind}')
			rendered := match expr.kind {
				.string { '${expr.delim}${expr.value}${expr.delim}' }
				.cstring { 'c${expr.delim}${expr.value}${expr.delim}' }
				.rune { '`${expr.value}`' }
				else { expr.value }
			}
			eprintln('${ind}    value: ${rendered}')
			eprintln('${ind}}')
		}
		StringInterLitExpr {
			eprintln('${ind}${label}StringInterLitExpr{')
			eprintln('${ind}    values:   ${expr.values}')
			eprintln('${ind}    expr_ids: ${expr.expr_ids}')
			eprintln('${ind}    fmts:     ${expr.fmts}')
			eprintln('${ind}}')
		}
		IdentExpr {
			eprintln('${ind}${label}IdentExpr{')
			eprintln('${ind}    value: \'${expr.value}\'')
			eprintln('${ind}}')
		}
		ContextExpr {
			eprintln('${ind}${label}ContextExpr{}')
		}
		EnumValueExpr {
			eprintln('${ind}${label}EnumValueExpr{')
			eprintln('${ind}    ident: \'${expr.ident}\'')
			eprintln('${ind}}')
		}
		CompTimeConstExpr {
			eprintln('${ind}${label}CompTimeConstExpr{ @${expr.namespace}.${expr.ident} }')
		}
		UnionOrStructInitExpr {
			eprintln('${ind}${label}UnionOrStructInitExpr{')
			eprintln('${ind}    type_ident: \'${expr.type_ident}\'')
			if expr.fields.len > 0 {
				eprintln('${ind}    fields: [')
				for kv in expr.fields {
					eprintln('${ind}        KeyValueExpr{')
					a.dump_expr(kv.key, depth + 3, 'key: ')
					a.dump_expr(kv.value, depth + 3, 'value: ')
					eprintln('${ind}        }')
				}
				eprintln('${ind}    ]')
			}
			eprintln('${ind}}')
		}
		ArrayInitExpr {
			eprintln('${ind}${label}ArrayInitExpr{')
			if expr.exprs.len > 0 {
				eprintln('${ind}    exprs: [')
				for elem_id in expr.exprs {
					a.dump_expr(elem_id, depth + 2, '')
				}
				eprintln('${ind}    ]')
			}
			if expr.init != c_nothing {
				a.dump_expr(expr.init, depth + 1, 'init: ')
			}
			if expr.cap != c_nothing {
				a.dump_expr(expr.cap, depth + 1, 'cap: ')
			}
			if expr.len != c_nothing {
				a.dump_expr(expr.len, depth + 1, 'len: ')
			}
			eprintln('${ind}}')
		}
		MapInitExpr {
			eprintln('${ind}${label}MapInitExpr{')
			if expr.kv_exprs.len > 0 {
				eprintln('${ind}    entries: [')
				for kv in expr.kv_exprs {
					eprintln('${ind}        KeyValueExpr{')
					a.dump_expr(kv.key, depth + 3, 'key: ')
					a.dump_expr(kv.value, depth + 3, 'value: ')
					eprintln('${ind}        }')
				}
				eprintln('${ind}    ]')
			}
			if expr.allocator != c_nothing {
				a.dump_expr(expr.allocator, depth + 1, '@allocator: ')
			}
			eprintln('${ind}}')
		}
		InfixExpr {
			eprintln('${ind}${label}InfixExpr{')
			eprintln('${ind}    operator: \'${expr.operator.lexeme}\'')
			a.dump_expr(expr.left, depth + 1, 'left: ')
			a.dump_expr(expr.right, depth + 1, 'right: ')
			eprintln('${ind}}')
		}
		PrefixExpr {
			eprintln('${ind}${label}PrefixExpr{')
			eprintln('${ind}    operator: \'${expr.operator.lexeme}\'')
			a.dump_expr(expr.right, depth + 1, 'right: ')
			eprintln('${ind}}')
		}
		AssignExpr {
			eprintln('${ind}${label}AssignExpr{')
			eprintln('${ind}    operator: \'${expr.operator.lexeme}\'')
			a.dump_expr(expr.left, depth + 1, 'left: ')
			a.dump_expr(expr.right, depth + 1, 'right: ')
			eprintln('${ind}}')
		}
		CallExpr {
			eprintln('${ind}${label}CallExpr{')
			if expr.is_spawn {
				eprintln('${ind}    is_spawn: true')
			}
			a.dump_expr(expr.callee, depth + 1, 'callee: ')
			if expr.args.len > 0 {
				eprintln('${ind}    args: [')
				for arg_id in expr.args {
					a.dump_expr(arg_id, depth + 2, '')
				}
				eprintln('${ind}    ]')
			}
			eprintln('${ind}}')
		}
		IndexExpr {
			eprintln('${ind}${label}IndexExpr{')
			a.dump_expr(expr.left, depth + 1, 'left: ')
			a.dump_expr(expr.index, depth + 1, 'index: ')
			eprintln('${ind}}')
		}
		MemberExpr {
			eprintln('${ind}${label}MemberExpr{')
			eprintln('${ind}    ident: \'${expr.ident}\'')
			a.dump_expr(expr.left, depth + 1, 'left: ')
			if expr.dyn_ident != c_nothing {
				a.dump_expr(expr.dyn_ident, depth + 1, 'dyn_ident: ')
			}
			eprintln('${ind}}')
		}
		GroupExpr {
			eprintln('${ind}${label}GroupExpr{')
			a.dump_expr(expr.expr, depth + 1, 'expr: ')
			eprintln('${ind}}')
		}
		FnExpr {
			eprintln('${ind}${label}FnExpr{')
			if expr.ident != '' {
				eprintln('${ind}    ident: \'${expr.ident}\'')
			}
			if expr.is_method {
				eprintln('${ind}    is_method: true')
			}
			if expr.params.len > 0 {
				eprintln('${ind}    params: [')
				for p in expr.params {
					eprintln('${ind}        FnParameter{')
					eprintln('${ind}            ident: \'${p.ident}\'')
					eprintln('${ind}            type: \'${p.type.ident()}\'')
					if p.is_variadic {
						eprintln('${ind}            is_variadic: true')
					}
					eprintln('${ind}        }')
				}
				eprintln('${ind}    ]')
			}
			if rt := expr.return_type.get() {
				eprintln('${ind}    return_type: \'${rt.ident()}\'')
			}
			if expr.captures.len > 0 {
				eprintln('${ind}    captures: [${expr.captures.map("'${it}'").join(', ')}]')
			}
			if foreign := expr.foreign.get() {
				eprintln('${ind}    foreign_lib: \'${foreign.lib}\'')
				if foreign.symbol != '' {
					eprintln('${ind}    foreign_symbol: \'${foreign.symbol}\'')
				}
			}
			a.dump_stmt(expr.body, depth + 1, 'body: ')
			eprintln('${ind}}')
		}
		CompTimeExpr {
			eprintln('${ind}${label}CompTimeExpr{')
			eprintln('${ind}    ident: \$${expr.ident}')
			a.dump_expr(expr.expr, depth + 1, 'expr: ')
			eprintln('${ind}}')
		}
		CastExpr {
			eprintln('${ind}${label}CastExpr{')
			eprintln('${ind}    type: \'${expr.type.ident()}\'')
			a.dump_expr(expr.expr, depth + 1, 'expr: ')
			eprintln('${ind}}')
		}
		IfExpr {
			eprintln('${ind}${label}IfExpr{')
			if expr.is_match() {
				a.dump_expr(expr.match_expr, depth + 1, 'match_expr: ')
			}
			a.dump_expr(expr.cond, depth + 1, 'cond: ')
			a.dump_stmt(expr.body, depth + 1, 'body: ')
			for i, elif in expr.elseif {
				eprintln('${ind}    elseif[${i}]: ElseIf{')
				for j, sid in elif.prelude {
					a.dump_stmt(sid, depth + 2, 'prelude[${j}]: ')
				}
				a.dump_expr(elif.cond, depth + 2, 'cond: ')
				a.dump_stmt(elif.body, depth + 2, 'body: ')
				eprintln('${ind}    }')
			}
			if expr.else != c_nothing {
				a.dump_stmt(expr.else, depth + 1, 'else: ')
			}
			eprintln('${ind}}')
		}
		ChanExpr {
			eprintln('${ind}${label}ChanExpr{ kind: .${expr.kind} }')
		}
		MarkExpr {
			eprintln('${ind}${label}MarkExpr{ kind: .${expr.kind} }')
		}
	}
}
