// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.types

$if @d.time_cat || @d.time_all {
	$import time
}

struct VisibleLocal {
	ident       string
	tid         types.TypeId
	decl_sid    ast.StmtId // `.decl` statement or `or { }` block (`err`)
	fn_expr     ast.ExprId // fn of a param
	param_index int = -1
}

struct LastPass {
	a           &ast.Ast = nil
	ts          &types.Types = nil
	locals      []VisibleLocal
	fn_start    int // index
	expr_buffer []ast.ExprId
	stmt_buffer []ast.StmtId
}

// last_pass walks the final AST of all units.
fn (c &Cat) last_pass() {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			c.trace_time('last_pass', sw.elapsed().nanoseconds())
		}
	}
	for unit in c.units {
		pass := LastPass{
			a:           unit.code_ast
			ts:          c.ts
			locals:      []VisibleLocal{cap: 64, @allocator: c.allocator}
			expr_buffer: []ast.ExprId{cap: 256, @allocator: c.allocator}
			stmt_buffer: []ast.StmtId{cap: 256, @allocator: c.allocator}
		}
		for sid in unit.code_ast.body {
			pass.walk_stmt(sid)
		}
		pass.locals.free()
		pass.expr_buffer.free()
		pass.stmt_buffer.free()
	}
}

fn (p &LastPass) walk_stmt(sid ast.StmtId) {
	a := p.a
	st := a.stmt_ref(sid)
	mark :: p.locals.len
	// Optimization: children are in buffers from `start` to `end` nested calls should use buffers *after* `end`
	expr_start :: int(p.expr_buffer.len)
	a.add_stmt_exprs(sid, &p.expr_buffer)
	expr_end :: int(p.expr_buffer.len)
	for i := expr_start; i < expr_end; i++ {
		p.walk_expr(p.expr_buffer[i])
	}
	p.expr_buffer.trim(expr_start)
	stmt_start :: int(p.stmt_buffer.len)
	a.add_stmt_stmts(sid, &p.stmt_buffer)
	stmt_end :: int(p.stmt_buffer.len)
	for i := stmt_start; i < stmt_end; i++ {
		p.walk_stmt(p.stmt_buffer[i])
	}
	p.stmt_buffer.trim(stmt_start)
	if st.kind == .decl {
		p.locals << VisibleLocal{
			ident:    st.data.decl.ident
			tid:      st.data.decl.type_hint_tid
			decl_sid: sid
		}
	} else if st.kind != .block || st.data.block.is_scoped {
		p.locals.trim(int(mark))
	}
}

fn (p &LastPass) walk_expr(id ast.ExprId) {
	a := p.a
	e := a.expr_ref(id)
	match e.kind {
		.basic_lit, .nil_lit, .enum_value, .context_expr, .comptime_const, .mark, .error_expr {
			return
		}
		.ident {
			p.mark_ident(e.data.ident.value)
			return
		}
		.fn_expr {
			p.walk_fn(id)
			return
		}
		.member {
			if p.reads_member_left(id) {
				p.walk_expr(e.data.ident.left)
			}
			if e.data.ident.dyn_ident != ast.c_nothing {
				p.walk_expr(e.data.ident.dyn_ident)
			}
			return
		}
		.call {
			// receiver of method call
			left :: a.expr(e.data.call.left)
			p.walk_expr(if left.kind == .member { left.data.ident.left } else { e.data.call.left })
			for arg in e.data.call.exprs {
				p.walk_expr(arg)
			}
			p.walk_scoped_stmt(e.data.call.or_block, true)
			return
		}
		.struct_init {
			// keys are field names
			for kv in e.data.struct_ini.kvs {
				p.walk_expr(kv.value)
			}
			return
		}
		else {}
	}
	expr_start :: int(p.expr_buffer.len)
	a.add_child_exprs(id, &p.expr_buffer)
	expr_end :: int(p.expr_buffer.len)
	for i := expr_start; i < expr_end; i++ {
		p.walk_expr(p.expr_buffer[i])
	}
	p.expr_buffer.trim(expr_start)
	stmt_start :: int(p.stmt_buffer.len)
	a.add_child_stmts(id, &p.stmt_buffer)
	stmt_end :: int(p.stmt_buffer.len)
	for i := stmt_start; i < stmt_end; i++ {
		p.walk_scoped_stmt(p.stmt_buffer[i], false)
	}
	p.stmt_buffer.trim(stmt_start)
}

fn (p &LastPass) walk_scoped_stmt(sid ast.StmtId, has_err bool) {
	if sid == ast.c_nothing {
		return
	}
	mark :: p.locals.len
	if has_err {
		p.locals << VisibleLocal{
			ident:    w.c_or_err_ident
			decl_sid: sid
		}
	}
	p.walk_stmt(sid)
	p.locals.trim(int(mark))
}

fn (p &LastPass) walk_fn(id ast.ExprId) {
	a := p.a
	f := a.fn_data(a.expr(id))
	for capture in f.captures {
		p.mark_ident(capture.ident)
	}
	outer_fn_start :: p.fn_start
	p.fn_start = int(p.locals.len)
	for i, param in f.params {
		p.locals << VisibleLocal{
			ident:       param.ident
			tid:         param.tid
			fn_expr:     id
			param_index: i
		}
	}
	for body in [2]ast.StmtId{f.body, f.modify_body} {
		if body != ast.c_nothing {
			p.walk_stmt(body)
		}
	}
	p.locals.trim(p.fn_start)
	p.fn_start = outer_fn_start
}

// find_local returns the index of innermost visible local `ident`, or -1.
fn (p &LastPass) find_local(ident string) int {
	for i := int(p.locals.len) - 1; i >= p.fn_start; i-- {
		if p.locals[i].ident == ident {
			return i
		}
	}
	return -1
}

// mark_ident marks `ident` as used.
fn (p &LastPass) mark_ident(ident string) {
	index :: p.find_local(ident)
	if index < 0 {
		return
	}
	local :: p.locals[index]
	if local.param_index >= 0 {
		p.a.fn_data(p.a.expr(local.fn_expr)).params[local.param_index].is_used = true
		return
	}
	st := p.a.stmt_ref(local.decl_sid)
	if st.kind == .decl {
		st.data.decl.is_used = true
	} else {
		st.data.block.is_err_used = true
	}
}

fn (p &LastPass) reads_member_left(id ast.ExprId) bool {
	e :: p.a.expr(id)
	left_tid :: p.type_of_value(e.data.ident.left)
	if left_tid <= 0 {
		return true
	}
	ts := p.ts
	base :: ts.unwrap_alias(left_tid)
	kind :: ts.kind_of(base)
	if kind == .fixed_array {
		return e.data.ident.value != 'len'
	}
	// assume member of struct a method value
	return (kind != .struct_type && kind != .union_type) || ts.has_field(base, e.data.ident.value)
}

fn (p &LastPass) type_of_value(id ast.ExprId) types.TypeId {
	ts := p.ts
	e :: p.a.expr(id)
	match e.kind {
		.ident {
			index :: p.find_local(e.data.ident.value)
			if index >= 0 {
				return p.locals[index].tid
			}
		}
		.member {
			left_tid :: p.type_of_value(e.data.ident.left)
			if left_tid > 0 {
				base :: ts.unwrap_alias(left_tid)
				kind :: ts.kind_of(base)
				if (kind == .struct_type || kind == .union_type) && ts.has_field(base, e.data.ident.value) {
					return ts.field_type(base, e.data.ident.value)
				}
			}
		}
		.group {
			return p.type_of_value(e.data.group.left)
		}
		else {}
	}
	return p.a.expr_type(id)
}
