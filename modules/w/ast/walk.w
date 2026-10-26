// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// child_exprs returns child expressions of `id`.
pub fn (a &Ast) child_exprs(id ExprId, al mem.Allocator) []ExprId {
	alloc :: __pick_allocator(al, context.@allocator)
	ids := []ExprId{cap: 4, @allocator: alloc}
	if id == c_nothing {
		return ids
	}
	e := a.expr(id)
	match e.kind {
		.error_expr, .nil_lit, .basic_lit, .ident, .context_expr, .enum_value, .comptime_const, .mark, .fn_expr {}
		.string_inter {
			for _, x in e.data.sinter.exprs {
				ids << x
			}
			ids << e.data.sinter.at_expr
		}
		.struct_init {
			for _, kv in e.data.struct_ini.kvs {
				ids << kv.key
				ids << kv.value
			}
		}
		.array_init {
			for _, x in e.data.array_ini.exprs {
				ids << x
			}
			ids << e.data.array_ini.init_id
			ids << e.data.array_ini.cap_id
			ids << e.data.array_ini.len_id
			ids << e.data.array_ini.alloc_id
		}
		.map_init {
			for _, kv in e.data.map_ini.kvs {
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
			for _, x in e.data.call.exprs {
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
			ids << e.data.if_.match_expr
			ids << e.data.if_.cond
			for _, ei in e.data.if_.elseif {
				ids << ei.cond
			}
		}
		.chan_expr {
			ids << e.data.chan_.cap_id
			ids << e.data.chan_.left
			ids << e.data.chan_.right
			for _, b in e.data.chan_.branches {
				ids << b.left
				ids << b.expr
			}
		}
	}
	return drop_nothing(ids)
}

// stmt_exprs returns the expressions of `id`.
pub fn (a &Ast) stmt_exprs(id StmtId, al mem.Allocator) []ExprId {
	alloc :: __pick_allocator(al, context.@allocator)
	ids := []ExprId{cap: 4, @allocator: alloc}
	if id == c_nothing {
		return ids
	}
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
			ids << s.data.for_.cond
			ids << s.data.for_.incr
		}
		.struct_decl {
			for _, f in s.data.struct_decl.struct_fields {
				ids << f.default_id
			}
		}
		.enum_decl {
			for _, f in s.data.enum_decl.enum_fields {
				ids << f.value_id
			}
		}
	}
	return drop_nothing(ids)
}

// fn_literals_in returns the fn literals in `id`.
pub fn (a &Ast) fn_literals_in(id ExprId, al mem.Allocator) []ExprId {
	alloc :: __pick_allocator(al, context.@allocator)
	found := []ExprId{@allocator: alloc}
	todo := []ExprId{cap: 8, @allocator: alloc}
	todo << id
	for todo.len > 0 {
		cur := todo.pop()
		if cur == c_nothing {
			continue
		}
		if a.expr(cur).kind == .fn_expr {
			found << cur
			continue
		}
		children := a.child_exprs(cur, alloc)
		for _, child in children {
			todo << child
		}
		children.free()
	}
	todo.free()
	return found
}

// drop_nothing removes the `c_nothing` entries of `ids` return it.
fn drop_nothing(ids []ExprId) []ExprId {
	kept := 0
	for i := 0; i < ids.len; i++ {
		if ids[i] != c_nothing {
			ids[kept] = ids[i]
			kept++
		}
	}
	for ids.len > kept {
		ids.pop()
	}
	return ids
}
