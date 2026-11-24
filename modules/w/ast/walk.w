// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// child_exprs returns child expressions of `id`.
pub fn (a &Ast) child_exprs(id ExprId, al mem.Allocator) []ExprId {
	ids := []ExprId{cap: 4, @allocator: __pick_allocator(al, context.@allocator)}
	a.add_child_exprs(id, &ids)
	return ids
}

// add_child_exprs adds the child expressions of `id` to `ids`.
pub fn (a &Ast) add_child_exprs(id ExprId, ids &[]ExprId) {
	if id == c_nothing {
		return
	}
	start :: int(ids.len)
	e := a.expr(id)
	match e.kind {
		.error_expr, .nil_lit, .basic_lit, .ident, .context_expr, .enum_value, .comptime_const, .mark, .fn_expr {}
		.string_inter {
			for x in a.sinter_data(e).exprs {
				ids << x
			}
			ids << a.sinter_data(e).at_expr
		}
		.struct_init {
			for kv in e.data.struct_ini.kvs {
				ids << kv.key
				ids << kv.value
			}
		}
		.array_init {
			for x in e.data.array_ini.exprs {
				ids << x
			}
			ids << e.data.array_ini.init_id
			ids << e.data.array_ini.cap_id
			ids << e.data.array_ini.len_id
			ids << e.data.array_ini.alloc_id
		}
		.map_init {
			for kv in e.data.map_ini.kvs {
				ids << kv.key
				ids << kv.value
			}
			ids << e.data.map_ini.alloc_id
		}
		.infix, .assign {
			ids << e.data.infix.left
			ids << e.data.infix.right
		}
		.prefix {
			ids << e.data.prefix.right
		}
		.call {
			ids << e.data.call.left
			for x in e.data.call.exprs {
				ids << x
			}
		}
		.index {
			ids << e.data.index.left
			ids << e.data.index.right
		}
		.member {
			ids << e.data.ident.left
			ids << e.data.ident.dyn_ident
		}
		.group, .cast_expr {
			ids << e.data.group.left
		}
		.comptime_expr {
			ids << e.data.ct.left
		}
		.if_expr {
			ids << e.data.if.match_expr
			ids << e.data.if.cond
			for ei in e.data.if.elseif {
				ids << ei.cond
			}
		}
		.chan_expr {
			ids << e.data.chan.cap_id
			ids << e.data.chan.left
			ids << e.data.chan.right
			for b in e.data.chan.branches {
				ids << b.left
				ids << b.expr
			}
		}
	}
	drop_nothing(ids, start)
}

// stmt_exprs returns the expressions of `id`.
pub fn (a &Ast) stmt_exprs(id StmtId, al mem.Allocator) []ExprId {
	ids := []ExprId{cap: 4, @allocator: __pick_allocator(al, context.@allocator)}
	a.add_stmt_exprs(id, &ids)
	return ids
}

// add_stmt_exprs adds the expressions of `id` to `ids`.
pub fn (a &Ast) add_stmt_exprs(id StmtId, ids &[]ExprId) {
	if id == c_nothing {
		return
	}
	start :: int(ids.len)
	s := a.stmt(id)
	match s.kind {
		.error_stmt, .block, .break_stmt, .continue_stmt, .alias_decl, .semicolon, .comptime_stmt, .c_block, .import_stmt, .context_push, .defer_stmt, .mark {}
		.assert_stmt {
			ids << s.data.es.expr
			ids << s.data.es.message
		}
		.expr_stmt, .return_stmt {
			ids << s.data.es.expr
		}
		.print_stmt {
			ids << s.data.print.expr
		}
		.decl {
			ids << s.data.decl.value
		}
		.for_stmt {
			ids << s.data.for.cond
			ids << s.data.for.incr
		}
		.struct_decl {
			for f in a.struct_decl_data(s).struct_fields {
				ids << f.default_id
				for attr in f.attributes {
					ids << attr.value
				}
			}
			for attr in a.struct_decl_data(s).attributes {
				ids << attr.value
			}
		}
		.enum_decl {
			for f in a.enum_decl_data(s).enum_fields {
				ids << f.value_id
			}
			for attr in a.enum_decl_data(s).attributes {
				ids << attr.value
			}
		}
	}
	drop_nothing(ids, start)
}

// child_stmts returns the child statements of `id`.
pub fn (a &Ast) child_stmts(id ExprId, al mem.Allocator) []StmtId {
	ids := []StmtId{cap: 4, @allocator: __pick_allocator(al, context.@allocator)}
	a.add_child_stmts(id, &ids)
	return ids
}

// add_child_stmts adds the child statements of `id` to `ids`.
pub fn (a &Ast) add_child_stmts(id ExprId, ids &[]StmtId) {
	if id == c_nothing {
		return
	}
	start :: int(ids.len)
	e := a.expr(id)
	match e.kind {
		.error_expr, .nil_lit, .basic_lit, .ident, .context_expr, .enum_value, .comptime_const, .mark, .string_inter, .struct_init, .array_init, .map_init, .infix, .assign, .prefix, .member, .group, .cast_expr, .comptime_expr {}
		.fn_expr {
			ids << a.fn_data(e).body
			ids << a.fn_data(e).modify_body
		}
		.call {
			ids << e.data.call.or_block
		}
		.index {
			ids << e.data.index.or_block
		}
		.if_expr {
			ids << e.data.if.body
			for ei in e.data.if.elseif {
				for sid in ei.prelude {
					ids << sid
				}
				ids << ei.body
			}
			ids << e.data.if.else_id
		}
		.chan_expr {
			ids << e.data.chan.or_block
			for b in e.data.chan.branches {
				ids << b.body
			}
		}
	}
	drop_nothing_stmts(ids, start)
}

// stmt_stmts returns the statements of `id`.
pub fn (a &Ast) stmt_stmts(id StmtId, al mem.Allocator) []StmtId {
	ids := []StmtId{cap: 4, @allocator: __pick_allocator(al, context.@allocator)}
	a.add_stmt_stmts(id, &ids)
	return ids
}

// add_stmt_stmts adds the statements of `id` to `ids`.
pub fn (a &Ast) add_stmt_stmts(id StmtId, ids &[]StmtId) {
	if id == c_nothing {
		return
	}
	start :: int(ids.len)
	s :: a.stmt(id)
	match s.kind {
		.error_stmt, .assert_stmt, .print_stmt, .expr_stmt, .decl, .break_stmt, .continue_stmt, .return_stmt, .struct_decl, .enum_decl, .alias_decl, .semicolon, .c_block, .import_stmt, .mark {}
		.block {
			for sid in s.data.block.body {
				ids << sid
			}
		}
		.for_stmt {
			ids << s.data.for.init
			for sid in s.data.for.prelude {
				ids << sid
			}
			ids << s.data.for.stmt_body
		}
		.comptime_stmt {
			ids << s.data.ct.stmt_body
		}
		.context_push, .defer_stmt {
			ids << s.data.defer.stmt_body
		}
	}
	drop_nothing_stmts(ids, start)
}

// drop_nothing_stmts removes the `c_nothing` ids from `start` on.
fn drop_nothing_stmts(ids &[]StmtId, start int) {
	kept := start
	for i := start; i < int(ids.len); i++ {
		if ids[i] != c_nothing {
			ids[kept] = ids[i]
			kept++
		}
	}
	ids.trim(kept)
}

// drop_nothing removes the `c_nothing` ids from `start` on.
fn drop_nothing(ids &[]ExprId, start int) {
	kept := start
	for i := start; i < int(ids.len); i++ {
		if ids[i] != c_nothing {
			ids[kept] = ids[i]
			kept++
		}
	}
	ids.trim(kept)
}
