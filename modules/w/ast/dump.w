// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings
$import w
$import w.types

fn istr(depth int, al mem.Allocator) string {
	return '    '.repeat(depth, al)
}

pub fn (a &Ast) dump(ts &types.Types) {
	arena := mem.make_arena(grow: true)
	defer {
		arena.free()
	}
	al := arena.allocator()
	eprintln('AST{')
	eprintln('    scope_id: \'${a.scope_id}\''@(al))
	eprintln('    type: ${enum_name('${a.kind}'@(al))}'@(al))
	eprintln('    body: [')
	for id in a.body {
		a.dump_stmt(ts, id, 2, '', al)
	}
	eprintln('    ]')
	eprintln('}')
}

fn enum_name(s string) string {
	return w.str_view(s, 1, int(s.len))
}

fn dump_strs(strs []string, al mem.Allocator) string {
	b := strings.new_builder(32, al)
	for i, s in strs {
		if i > 0 {
			b.write_string(', ')
		}
		b.write_string('\'${s}\''@(al))
	}
	return b.clone(al)
}

fn dump_captures(captures []FnCapture, al mem.Allocator) string {
	b := strings.new_builder(32, al)
	for i, c in captures {
		if i > 0 {
			b.write_string(', ')
		}
		b.write_string(if c.by_ref { '\'&${c.ident}\''@(al) } else { '\'${c.ident}\''@(al) })
	}
	return b.clone(al)
}

fn dump_ids(ids []ExprId, al mem.Allocator) string {
	b := strings.new_builder(32, al)
	b.write_string('[')
	for i, id in ids {
		if i > 0 {
			b.write_string(', ')
		}
		b.write_string('${id}'@(al))
	}
	b.write_string(']')
	return b.clone(al)
}

fn (a &Ast) dump_stmt(ts &types.Types, id StmtId, depth int, label string, al mem.Allocator) {
	ind :: istr(depth, al)
	if id == c_nothing {
		eprintln('${ind}${label}<nothing>'@(al))
		return
	}
	stmt := a.stmt(id)
	match stmt.kind {
		.error_stmt {
			eprintln('${ind}${label}ErrorStmt{'@(al))
			eprintln('${ind}    value: \'undefined statement\''@(al))
			eprintln('${ind}}'@(al))
		}
		.assert_stmt {
			eprintln('${ind}${label}AssertStmt{'@(al))
			a.dump_expr(ts, stmt.data.es.expr, depth + 1, 'expr: ', al)
			eprintln('${ind}}'@(al))
		}
		.print_stmt {
			eprintln('${ind}${label}PrintStmt{'@(al))
			eprintln('${ind}  kind: ${enum_name('${stmt.data.print.print_kind}'@(al))}'@(al))
			a.dump_expr(ts, stmt.data.print.expr, depth + 1, 'expr: ', al)
			eprintln('${ind}}'@(al))
		}
		.block {
			eprintln('${ind}${label}BlockStmt{'@(al))
			for child_id in stmt.data.block.body {
				a.dump_stmt(ts, child_id, depth + 1, '', al)
			}
			eprintln('${ind}}'@(al))
		}
		.expr_stmt {
			eprintln('${ind}${label}ExprStmt{'@(al))
			a.dump_expr(ts, stmt.data.es.expr, depth + 1, 'expr: ', al)
			eprintln('${ind}}'@(al))
		}
		.decl {
			d := stmt.data.decl
			op :: if d.hints.has(.const) { '::' } else { ':=' }
			eprintln('${ind}${label}DeclStmt{'@(al))
			eprintln('${ind}    op: \'${op}\''@(al))
			eprintln('${ind}    ident: \'${d.ident}\''@(al))
			if d.foreign_lib != '' {
				eprintln('${ind}    foreign: \$foreign ${d.foreign_lib} \'${d.foreign_symbol}\''@(al))
			} else {
				a.dump_expr(ts, d.value, depth + 1, 'value: ', al)
			}
			eprintln('${ind}}'@(al))
		}
		.for_stmt {
			f :: stmt.data.for
			match f.style {
				.for {
					eprintln('${ind}${label}ForStmt{'@(al))
					eprintln('${ind}    style: for'@(al))
					if f.init != c_nothing {
						a.dump_stmt(ts, f.init, depth + 1, 'init: ', al)
					}
					if f.cond != c_nothing {
						a.dump_expr(ts, f.cond, depth + 1, 'cond: ', al)
					}
					if f.incr != c_nothing {
						a.dump_expr(ts, f.incr, depth + 1, 'incr: ', al)
					}
				}
				.while {
					eprintln('${ind}${label}ForStmt{'@(al))
					eprintln('${ind}    style: while'@(al))
					if f.cond != c_nothing {
						a.dump_expr(ts, f.cond, depth + 1, 'cond: ', al)
					}
				}
				.for_in_range {
					eprintln('${ind}${label}ForStmt{'@(al))
					eprintln('${ind}    style: for_in_range'@(al))
					eprintln('${ind}    ident: \'${f.ident}\''@(al))
					if f.cond != c_nothing {
						a.dump_expr(ts, f.cond, depth + 1, 'start: ', al)
					}
					if f.incr != c_nothing {
						a.dump_expr(ts, f.incr, depth + 1, 'end: ', al)
					}
				}
				.for_in_array {
					eprintln('${ind}${label}ForStmt{'@(al))
					eprintln('${ind}    style: for_in_array'@(al))
					if f.key_ident != '' {
						eprintln('${ind}    key_ident: \'${f.key_ident}\''@(al))
					}
					eprintln('${ind}    ident: \'${f.ident}\''@(al))
					if f.cond != c_nothing {
						a.dump_expr(ts, f.cond, depth + 1, 'iterable: ', al)
					}
				}
			}
			a.dump_stmt(ts, f.stmt_body, depth + 1, 'body: ', al)
			eprintln('${ind}}'@(al))
		}
		.break_stmt {
			eprintln('${ind}${label}BreakStmt{${stmt.data.scoperef.label}}'@(al))
		}
		.continue_stmt {
			eprintln('${ind}${label}ContinueStmt{${stmt.data.scoperef.label}}'@(al))
		}
		.return_stmt {
			eprintln('${ind}${label}ReturnStmt{'@(al))
			if stmt.data.es.expr != c_nothing {
				a.dump_expr(ts, stmt.data.es.expr, depth + 1, 'expr: ', al)
			}
			eprintln('${ind}}'@(al))
		}
		.struct_decl {
			eprintln('${ind}${label}UnionOrStructDeclStmt{'@(al))
			eprintln('${ind}    ident: \'${a.struct_decl_data(stmt).ident}\''@(al))
			for field in a.struct_decl_data(stmt).struct_fields {
				eprintln('${ind}    StructField{'@(al))
				eprintln('${ind}        ident: \'${field.ident}\''@(al))
				eprintln('${ind}        type: \'${ts.ident(field.tid)}\''@(al))
				if field.default_id != c_nothing {
					a.dump_expr(ts, field.default_id, depth + 2, 'default: ', al)
				}
				eprintln('${ind}    }'@(al))
			}
			eprintln('${ind}}'@(al))
		}
		.enum_decl {
			eprintln('${ind}${label}EnumDeclStmt{'@(al))
			eprintln('${ind}    ident: \'${a.enum_decl_data(stmt).ident}\''@(al))
			eprintln('${ind}    as_type: \'${(a.enum_decl_data(stmt).as_prim).name()}\''@(al))
			for field in a.enum_decl_data(stmt).enum_fields {
				eprintln('${ind}    EnumField{'@(al))
				eprintln('${ind}        ident: \'${field.ident}\''@(al))
				if field.value_id != c_nothing {
					a.dump_expr(ts, field.value_id, depth + 2, 'value: ', al)
				}
				eprintln('${ind}    }'@(al))
			}
			eprintln('${ind}}'@(al))
		}
		.alias_decl {
			eprintln('${ind}${label}AliasDeclStmt{'@(al))
			eprintln('${ind}    ident: \'${stmt.data.alias_decl.ident}\''@(al))
			eprintln('${ind}    target_type: \'${ts.ident(stmt.data.alias_decl.target_tid)}\''@(al))
			eprintln('${ind}}'@(al))
		}
		.semicolon {
			eprintln('${ind}${label}SemicolonStmt{}'@(al))
		}
		.c_block {
			eprintln('${ind}${label}CBlockStmt{ lib: \'${stmt.data.cblock.lib}\', lines: [${dump_strs(stmt.data.cblock.lines, al)}] }'@(al))
		}
		.comptime_stmt {
			eprintln('${ind}${label}CompTimeStmt{'@(al))
			eprintln('${ind}    ident: \$${ct_ident_name(stmt.data.ct.ct_ident)}'@(al))
			a.dump_stmt(ts, stmt.data.ct.stmt_body, depth + 1, 'stmt: ', al)
			eprintln('${ind}}'@(al))
		}
		.import_stmt {
			eprintln('${ind}${label}ImportStmt{'@(al))
			eprintln('${ind}    alias: \'${stmt.data.import.alias_name}\''@(al))
			eprintln('${ind}    source: ${stmt.data.import.source_string(al)}'@(al))
			eprintln('${ind}}'@(al))
		}
		.context_push {
			eprintln('${ind}${label}ContextPushStmt{'@(al))
			a.dump_stmt(ts, stmt.data.defer.stmt_body, depth + 1, 'body: ', al)
			eprintln('${ind}}'@(al))
		}
		.defer_stmt {
			mode :: if stmt.data.defer.defer_fn_mode { 'function' } else { 'scoped' }
			eprintln('${ind}${label}DeferStmt{'@(al))
			eprintln('${ind}    mode: .${mode}'@(al))
			a.dump_stmt(ts, stmt.data.defer.stmt_body, depth + 1, 'body: ', al)
			eprintln('${ind}}'@(al))
		}
		.mark {
			eprintln('${ind}${label}MarkStmt{ kind: .${mark_kind_name(stmt.data.mark.mark_kind)} }'@(al))
		}
	}
}

fn (a &Ast) dump_expr(ts &types.Types, id ExprId, depth int, label string, al mem.Allocator) {
	ind :: istr(depth, al)
	if id == c_nothing {
		eprintln('${ind}${label}<nothing>'@(al))
		return
	}
	expr := a.expr(id)
	match expr.kind {
		.error_expr {
			eprintln('${ind}${label}ErrorExpr{'@(al))
			eprintln('${ind}    value: \'${expr.data.err.text}\''@(al))
			eprintln('${ind}}'@(al))
		}
		.nil_lit {
			eprintln('${ind}${label}NilExpr{}'@(al))
		}
		.basic_lit {
			lit :: expr.data.lit
			eprintln('${ind}${label}BasicLitExpr{'@(al))
			eprintln('${ind}    kind:  ${enum_name('${lit.lit_kind}'@(al))}'@(al))
			rendered :: match lit.lit_kind {
				.string { '${lit.delim}${lit.value}${lit.delim}'@(al) }
				.cstring { 'c${lit.delim}${lit.value}${lit.delim}'@(al) }
				.rune { '`${lit.value}`'@(al) }
				else { lit.value }
			}
			eprintln('${ind}    value: ${rendered}'@(al))
			eprintln('${ind}}'@(al))
		}
		.string_inter {
			eprintln('${ind}${label}StringInterLitExpr{'@(al))
			eprintln('${ind}    values:   [${dump_strs(a.sinter_data(expr).strs, al)}]'@(al))
			eprintln('${ind}    expr_ids: ${dump_ids(a.sinter_data(expr).exprs, al)}'@(al))
			eprintln('${ind}    fmts:     [${dump_strs(a.sinter_data(expr).fmts, al)}]'@(al))
			eprintln('${ind}}'@(al))
		}
		.ident {
			eprintln('${ind}${label}IdentExpr{'@(al))
			eprintln('${ind}    value: \'${expr.data.ident.value}\''@(al))
			eprintln('${ind}}'@(al))
		}
		.context_expr {
			eprintln('${ind}${label}ContextExpr{}'@(al))
		}
		.enum_value {
			eprintln('${ind}${label}EnumValueExpr{'@(al))
			eprintln('${ind}    ident: \'${expr.data.ident.value}\''@(al))
			eprintln('${ind}}'@(al))
		}
		.comptime_const {
			eprintln('${ind}${label}CompTimeConstExpr{ @${expr.data.ct_const.namespace}.${expr.data.ct_const.value} }'@(al))
		}
		.struct_init {
			eprintln('${ind}${label}UnionOrStructInitExpr{'@(al))
			eprintln('${ind}    type_ident: \'${expr.data.struct_ini.value}\''@(al))
			if expr.data.struct_ini.kvs.len > 0 {
				eprintln('${ind}    fields: ['@(al))
				for kv in expr.data.struct_ini.kvs {
					eprintln('${ind}        KeyValueExpr{'@(al))
					a.dump_expr(ts, kv.key, depth + 3, 'key: ', al)
					a.dump_expr(ts, kv.value, depth + 3, 'value: ', al)
					eprintln('${ind}        }'@(al))
				}
				eprintln('${ind}    ]'@(al))
			}
			eprintln('${ind}}'@(al))
		}
		.array_init {
			ai :: expr.data.array_ini
			eprintln('${ind}${label}ArrayInitExpr{'@(al))
			if ai.exprs.len > 0 {
				eprintln('${ind}    exprs: ['@(al))
				for elem_id in ai.exprs {
					a.dump_expr(ts, elem_id, depth + 2, '', al)
				}
				eprintln('${ind}    ]'@(al))
			}
			if ai.init_id != c_nothing {
				a.dump_expr(ts, ai.init_id, depth + 1, 'init: ', al)
			}
			if ai.cap_id != c_nothing {
				a.dump_expr(ts, ai.cap_id, depth + 1, 'cap: ', al)
			}
			if ai.len_id != c_nothing {
				a.dump_expr(ts, ai.len_id, depth + 1, 'len: ', al)
			}
			eprintln('${ind}}'@(al))
		}
		.map_init {
			eprintln('${ind}${label}MapInitExpr{'@(al))
			if expr.data.map_ini.kvs.len > 0 {
				eprintln('${ind}    entries: ['@(al))
				for kv in expr.data.map_ini.kvs {
					eprintln('${ind}        KeyValueExpr{'@(al))
					a.dump_expr(ts, kv.key, depth + 3, 'key: ', al)
					a.dump_expr(ts, kv.value, depth + 3, 'value: ', al)
					eprintln('${ind}        }'@(al))
				}
				eprintln('${ind}    ]'@(al))
			}
			if expr.data.map_ini.alloc_id != c_nothing {
				a.dump_expr(ts, expr.data.map_ini.alloc_id, depth + 1, '@allocator: ', al)
			}
			eprintln('${ind}}'@(al))
		}
		.infix {
			eprintln('${ind}${label}InfixExpr{'@(al))
			eprintln('${ind}    operator: \'${expr.data.infix.operator.lexeme}\''@(al))
			a.dump_expr(ts, expr.data.infix.left, depth + 1, 'left: ', al)
			a.dump_expr(ts, expr.data.infix.right, depth + 1, 'right: ', al)
			eprintln('${ind}}'@(al))
		}
		.prefix {
			eprintln('${ind}${label}PrefixExpr{'@(al))
			eprintln('${ind}    operator: \'${expr.data.prefix.operator.lexeme}\''@(al))
			a.dump_expr(ts, expr.data.prefix.right, depth + 1, 'right: ', al)
			eprintln('${ind}}'@(al))
		}
		.assign {
			eprintln('${ind}${label}AssignExpr{'@(al))
			eprintln('${ind}    operator: \'${expr.data.infix.operator.lexeme}\''@(al))
			a.dump_expr(ts, expr.data.infix.left, depth + 1, 'left: ', al)
			a.dump_expr(ts, expr.data.infix.right, depth + 1, 'right: ', al)
			eprintln('${ind}}'@(al))
		}
		.call {
			eprintln('${ind}${label}CallExpr{'@(al))
			if expr.data.call.is_spawn {
				eprintln('${ind}    is_spawn: true'@(al))
			}
			a.dump_expr(ts, expr.data.call.left, depth + 1, 'callee: ', al)
			if expr.data.call.exprs.len > 0 {
				eprintln('${ind}    args: ['@(al))
				for arg_id in expr.data.call.exprs {
					a.dump_expr(ts, arg_id, depth + 2, '', al)
				}
				eprintln('${ind}    ]'@(al))
			}
			eprintln('${ind}}'@(al))
		}
		.index {
			eprintln('${ind}${label}IndexExpr{'@(al))
			a.dump_expr(ts, expr.data.index.left, depth + 1, 'left: ', al)
			a.dump_expr(ts, expr.data.index.right, depth + 1, 'index: ', al)
			eprintln('${ind}}'@(al))
		}
		.member {
			eprintln('${ind}${label}MemberExpr{'@(al))
			eprintln('${ind}    ident: \'${expr.data.ident.value}\''@(al))
			a.dump_expr(ts, expr.data.ident.left, depth + 1, 'left: ', al)
			if expr.data.ident.dyn_ident != c_nothing {
				a.dump_expr(ts, expr.data.ident.dyn_ident, depth + 1, 'dyn_ident: ', al)
			}
			eprintln('${ind}}'@(al))
		}
		.group {
			eprintln('${ind}${label}GroupExpr{'@(al))
			a.dump_expr(ts, expr.data.group.left, depth + 1, 'expr: ', al)
			eprintln('${ind}}'@(al))
		}
		.fn_expr {
			f :: a.fn_data(expr)
			eprintln('${ind}${label}FnExpr{'@(al))
			if f.value != '' {
				eprintln('${ind}    ident: \'${f.value}\''@(al))
			}
			if f.is_method {
				eprintln('${ind}    is_method: true'@(al))
			}
			if f.params.len > 0 {
				eprintln('${ind}    params: ['@(al))
				for p in f.params {
					eprintln('${ind}        FnParameter{'@(al))
					eprintln('${ind}            ident: \'${p.ident}\''@(al))
					eprintln('${ind}            type: \'${ts.ident(p.tid)}\''@(al))
					if p.is_variadic {
						eprintln('${ind}            is_variadic: true'@(al))
					}
					eprintln('${ind}        }'@(al))
				}
				eprintln('${ind}    ]'@(al))
			}
			if f.return_tid != types.c_tid_nothing {
				eprintln('${ind}    return_type: \'${ts.ident(f.return_tid)}\''@(al))
			}
			if f.captures.len > 0 {
				eprintln('${ind}    captures: [${dump_captures(f.captures, al)}]'@(al))
			}
			if f.foreign_lib != '' {
				eprintln('${ind}    foreign_lib: \'${f.foreign_lib}\''@(al))
				if f.foreign_symbol != '' {
					eprintln('${ind}    foreign_symbol: \'${f.foreign_symbol}\''@(al))
				}
			}
			a.dump_stmt(ts, f.body, depth + 1, 'body: ', al)
			eprintln('${ind}}'@(al))
		}
		.comptime_expr {
			eprintln('${ind}${label}CompTimeExpr{'@(al))
			eprintln('${ind}    ident: \$${ct_ident_name(expr.data.ct.ct_ident)}'@(al))
			a.dump_expr(ts, expr.data.ct.left, depth + 1, 'expr: ', al)
			eprintln('${ind}}'@(al))
		}
		.cast_expr {
			eprintln('${ind}${label}CastExpr{'@(al))
			eprintln('${ind}    type: \'${ts.ident(expr.data.group.tid)}\''@(al))
			a.dump_expr(ts, expr.data.group.left, depth + 1, 'expr: ', al)
			eprintln('${ind}}'@(al))
		}
		.if_expr {
			ie :: expr.data.if
			eprintln('${ind}${label}IfExpr{'@(al))
			if ie.match_expr != c_nothing {
				a.dump_expr(ts, ie.match_expr, depth + 1, 'match_expr: ', al)
			}
			a.dump_expr(ts, ie.cond, depth + 1, 'cond: ', al)
			a.dump_stmt(ts, ie.body, depth + 1, 'body: ', al)
			for i, elif in ie.elseif {
				eprintln('${ind}    elseif[${i}]: ElseIf{'@(al))
				for j, sid in elif.prelude {
					a.dump_stmt(ts, sid, depth + 2, 'prelude[${j}]: '@(al), al)
				}
				a.dump_expr(ts, elif.cond, depth + 2, 'cond: ', al)
				a.dump_stmt(ts, elif.body, depth + 2, 'body: ', al)
				eprintln('${ind}    }'@(al))
			}
			if ie.else_id != c_nothing {
				a.dump_stmt(ts, ie.else_id, depth + 1, 'else: ', al)
			}
			eprintln('${ind}}'@(al))
		}
		.chan_expr {
			eprintln('${ind}${label}ChanExpr{ kind: ${expr.data.chan.chan_kind} }'@(al))
		}
		.mark {
			eprintln('${ind}${label}MarkExpr{ kind: .${mark_kind_name(expr.data.mark.mark_kind)} }'@(al))
		}
	}
}
