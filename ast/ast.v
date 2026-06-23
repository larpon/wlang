// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module ast

import w

// W uses a "flat" AST approach in contrast to traditional tree-based ASTs.

pub type ExprId = u32 // represents indicies in AST.exprs
pub type StmtId = u32 // represents indicies in AST.stmts

// Sentinel value for "no child" / absent optional
pub const c_nothing = u32(0)

// offset returns an offset of `ExprId` by `off` indicies.
pub fn (id ExprId) offset(off u32) ExprId {
	if id == c_nothing {
		return ExprId(c_nothing)
	}
	return ExprId(id + off - 1)
}

// offset returns an offset of `StmtId` by `off` indicies.
pub fn (id StmtId) offset(off u32) StmtId {
	if id == c_nothing {
		return StmtId(c_nothing)
	}
	return StmtId(id + off - 1)
}

pub type Node = AST | ExprId | StmtId
pub type ScopeNode = Expr | Stmt

pub enum ASTType {
	program
	module
}

pub struct AST {
pub mut:
	type     ASTType
	body     []StmtId
	errors   []w.WError
	scope_id string
	// node "pools" - index 0 is reserved (sentinel)
	exprs []Expr
	stmts []Stmt

	comments []Comment // In source order
}

pub fn (mut a AST) init_pools() {
	a.exprs << Expr(ErrorExpr{})
	a.stmts << Stmt(ErrorStmt{})
}

pub fn (mut a AST) free() {
	unsafe {
		a.exprs.free()
		a.stmts.free()
		a.body.free()
		a.errors.free()
	}
}

pub fn (mut a AST) make_expr(expr Expr) ExprId {
	a.exprs << expr
	return ExprId(u32(a.exprs.len - 1))
}

pub fn (mut a AST) make_stmt(stmt Stmt) StmtId {
	a.stmts << stmt
	return StmtId(u32(a.stmts.len - 1))
}

pub fn (a &AST) expr(id ExprId) Expr {
	return a.exprs[id]
}

pub fn (a &AST) stmt(id StmtId) Stmt {
	return a.stmts[id]
}

pub fn (mut a AST) set_expr(id ExprId, expr Expr) {
	a.exprs[id] = expr
}

pub fn (mut a AST) set_stmt(id StmtId, stmt Stmt) {
	a.stmts[id] = stmt
}

pub fn (a &AST) scope_string() string {
	mut body := ''
	for id in a.body {
		body += '${a.stmt(id).scope_string(a)}'
	}
	return body
}

pub fn (a &AST) lookup_ident(ident string) ?Expr {
	for id in a.body {
		if expr := a.stmt(id).lookup_ident(a, ident) {
			return expr
		}
	}
	return none
}

// has_errors returns `true` if AST has any errors.
pub fn (a &AST) has_errors() bool {
	return a.errors.len > 0
}

// merge merges `other` `AST` into this `AST`.
// merge returns the offset-adjusted body `StmtId`.
pub fn (mut a AST) merge(other &AST) []StmtId {
	expr_off := u32(a.exprs.len)
	stmt_off := u32(a.stmts.len)

	// Append other's pool entries (skip index 0 sentinel in other)
	for i := 1; i < other.exprs.len; i++ {
		a.exprs << offset_expr(other.exprs[i], expr_off, stmt_off)
	}
	for i := 1; i < other.stmts.len; i++ {
		a.stmts << offset_stmt(other.stmts[i], expr_off, stmt_off)
	}

	// Return other's body with offsets applied
	mut body := []StmtId{cap: other.body.len}
	for id in other.body {
		body << id.offset(stmt_off)
	}
	return body
}

fn offset_expr(e Expr, expr_off u32, stmt_off u32) Expr {
	return match e {
		UnionOrStructInitExpr {
			mut fields := []KeyValueExpr{cap: e.fields.len}
			for kv in e.fields {
				fields << KeyValueExpr{
					key:   kv.key.offset(expr_off)
					value: kv.value.offset(expr_off)
				}
			}
			Expr(UnionOrStructInitExpr{
				pos:             e.pos
				type_ident:      e.type_ident
				is_union:        e.is_union
				fields:          fields
				origin_scope_id: e.origin_scope_id
			})
		}
		ArrayInitExpr {
			Expr(ArrayInitExpr{
				pos:   e.pos
				type:  e.type
				exprs: e.exprs.map(it.offset(expr_off))
				init:  e.init.offset(expr_off)
				cap:   e.cap.offset(expr_off)
				len:   e.len.offset(expr_off)
			})
		}
		MapInitExpr {
			mut kv_exprs := []KeyValueExpr{cap: e.kv_exprs.len}
			for kv in e.kv_exprs {
				kv_exprs << KeyValueExpr{
					key:   kv.key.offset(expr_off)
					value: kv.value.offset(expr_off)
				}
			}
			Expr(MapInitExpr{
				pos:        e.pos
				key_type:   e.key_type
				value_type: e.value_type
				kv_exprs:   kv_exprs
				allocator:  e.allocator.offset(expr_off)
			})
		}
		InfixExpr {
			Expr(InfixExpr{
				pos:      e.pos
				left:     e.left.offset(expr_off)
				operator: e.operator
				right:    e.right.offset(expr_off)
			})
		}
		PrefixExpr {
			Expr(PrefixExpr{
				pos:      e.pos
				operator: e.operator
				right:    e.right.offset(expr_off)
			})
		}
		AssignExpr {
			Expr(AssignExpr{
				pos:      e.pos
				left:     e.left.offset(expr_off)
				operator: e.operator
				right:    e.right.offset(expr_off)
			})
		}
		CallExpr {
			Expr(CallExpr{
				pos:      e.pos
				callee:   e.callee.offset(expr_off)
				args:     e.args.map(it.offset(expr_off))
				scope_id: e.scope_id
			})
		}
		IndexExpr {
			Expr(IndexExpr{
				pos:   e.pos
				left:  e.left.offset(expr_off)
				index: e.index.offset(expr_off)
			})
		}
		MemberExpr {
			Expr(MemberExpr{
				pos:      e.pos
				left:     e.left.offset(expr_off)
				ident:    e.ident
				scope_id: e.scope_id
			})
		}
		GroupExpr {
			Expr(GroupExpr{
				pos:  e.pos
				expr: e.expr.offset(expr_off)
			})
		}
		FnExpr {
			Expr(FnExpr{
				pos:         e.pos
				ident:       e.ident
				body:        e.body.offset(stmt_off)
				scope_id:    e.scope_id
				params:      e.params
				captures:    e.captures
				is_method:   e.is_method
				return_type: e.return_type
				foreign:     e.foreign
			})
		}
		CompTimeExpr {
			Expr(CompTimeExpr{
				pos:   e.pos
				ident: e.ident
				expr:  e.expr.offset(expr_off)
			})
		}
		CastExpr {
			Expr(CastExpr{
				pos:  e.pos
				type: e.type
				expr: e.expr.offset(expr_off)
			})
		}
		IfExpr {
			mut elseifs := []ElseIf{cap: e.elseif.len}
			for el in e.elseif {
				elseifs << ElseIf{
					pos:  el.pos
					cond: el.cond.offset(expr_off)
					body: el.body.offset(stmt_off)
				}
			}
			Expr(IfExpr{
				pos:        e.pos
				is_expr:    e.is_expr
				match_expr: e.match_expr.offset(expr_off)
				cond:       e.cond.offset(expr_off)
				body:       e.body.offset(stmt_off)
				elseif:     elseifs
				else:       e.else.offset(stmt_off)
			})
		}
		// Leaf nodes - no children to offset
		else {
			e
		}
	}
}

fn offset_stmt(s Stmt, expr_off u32, stmt_off u32) Stmt {
	return match s {
		AssertStmt {
			Stmt(AssertStmt{
				pos:  s.pos
				expr: s.expr.offset(expr_off)
			})
		}
		PrintStmt {
			Stmt(PrintStmt{
				pos:  s.pos
				expr: s.expr.offset(expr_off)
			})
		}
		BlockStmt {
			Stmt(BlockStmt{
				pos:       s.pos
				body:      s.body.map(it.offset(stmt_off))
				is_scoped: s.is_scoped
				scope_id:  s.scope_id
			})
		}
		ExprStmt {
			Stmt(ExprStmt{
				pos:  s.pos
				expr: s.expr.offset(expr_off)
			})
		}
		DeclStmt {
			Stmt(DeclStmt{
				pos:      s.pos
				ident:    s.ident
				scope_id: s.scope_id
				value:    s.value.offset(expr_off)
				hints:    s.hints
				foreign:  s.foreign
			})
		}
		ForStmt {
			Stmt(ForStmt{
				pos:   s.pos
				init:  s.init.offset(stmt_off)
				cond:  s.cond.offset(expr_off)
				incr:  s.incr.offset(expr_off)
				body:  s.body.offset(stmt_off)
				style: s.style
				ident: s.ident
			})
		}
		ReturnStmt {
			Stmt(ReturnStmt{
				pos:  s.pos
				expr: s.expr.offset(expr_off)
			})
		}
		UnionOrStructDeclStmt {
			mut fields := []StructField{cap: s.fields.len}
			for f in s.fields {
				fields << StructField{
					pos:     f.pos
					ident:   f.ident
					type:    f.type
					default: f.default.offset(expr_off)
				}
			}
			Stmt(UnionOrStructDeclStmt{
				pos:      s.pos
				ident:    s.ident
				scope_id: s.scope_id
				fields:   fields
				hints:    s.hints
			})
		}
		CompTimeStmt {
			Stmt(CompTimeStmt{
				pos:      s.pos
				ident:    s.ident
				stmt:     s.stmt.offset(stmt_off)
				scope_id: s.scope_id
			})
		}
		ImportStmt {
			Stmt(ImportStmt{
				pos:    s.pos
				source: s.source.offset(expr_off)
				alias:  s.alias
			})
		}
		ContextPushStmt {
			Stmt(ContextPushStmt{
				pos:  s.pos
				body: s.body.offset(stmt_off)
			})
		}
		EnumDeclStmt {
			mut fields := []EnumField{cap: s.fields.len}
			for f in s.fields {
				fields << EnumField{
					pos:   f.pos
					ident: f.ident
					value: f.value.offset(expr_off)
				}
			}
			Stmt(EnumDeclStmt{
				pos:      s.pos
				ident:    s.ident
				scope_id: s.scope_id
				as_type:  s.as_type
				fields:   fields
				hints:    s.hints
			})
		}
		AliasDeclStmt {
			Stmt(AliasDeclStmt{
				pos:         s.pos
				ident:       s.ident
				scope_id:    s.scope_id
				target_type: s.target_type
				hints:       s.hints
			})
		}
		// Leaf nodes - no children to offset
		else {
			s
		}
	}
}

pub enum MarkKind {
	deleted
	context_init_end // NOTE: NO-OP used to mark the end of the implicit `context`, used for easier testing of byte code
	builtin_end      // NOTE: NO-OP marking the end of injected builtin/module declarations, used for easier testing of byte code
}

// MarkStmt is used for various(?) marks in the AST...
pub struct MarkStmt {
pub mut:
	pos  w.Pos
	kind MarkKind
}

// MarkExpr is used for various(?) marks in the AST...
pub struct MarkExpr {
pub mut:
	pos  w.Pos
	kind MarkKind
}

// delete_expr replaces `exprs` slot `id` (and any children) with `MarkExpr{kind: .deleted}` / `MarkStmt{kind: .deleted}` nodes.
pub fn (mut a AST) delete_expr(id ExprId) {
	if id == c_nothing {
		return
	}
	expr := a.expr(id)
	match expr {
		ErrorExpr, NilExpr, BasicLitExpr, IdentExpr, ContextExpr, EnumValueExpr, CompTimeConstExpr,
		MarkExpr {}
		UnionOrStructInitExpr {
			for kv in expr.fields {
				a.delete_expr(kv.key)
				a.delete_expr(kv.value)
			}
		}
		ArrayInitExpr {
			for eid in expr.exprs {
				a.delete_expr(eid)
			}
		}
		MapInitExpr {
			for kv in expr.kv_exprs {
				a.delete_expr(kv.key)
				a.delete_expr(kv.value)
			}
			a.delete_expr(expr.allocator)
		}
		InfixExpr, AssignExpr {
			a.delete_expr(expr.left)
			a.delete_expr(expr.right)
		}
		PrefixExpr {
			a.delete_expr(expr.right)
		}
		CallExpr {
			a.delete_expr(expr.callee)
			for arg_id in expr.args {
				a.delete_expr(arg_id)
			}
		}
		IndexExpr {
			a.delete_expr(expr.left)
			a.delete_expr(expr.index)
		}
		MemberExpr {
			a.delete_expr(expr.left)
		}
		GroupExpr, CompTimeExpr, CastExpr {
			a.delete_expr(expr.expr)
		}
		FnExpr {
			a.delete_stmt(expr.body)
		}
		IfExpr {
			a.delete_expr(expr.match_expr)
			a.delete_expr(expr.cond)
			a.delete_stmt(expr.body)
			for elif in expr.elseif {
				a.delete_expr(elif.cond)
				a.delete_stmt(elif.body)
			}
			a.delete_stmt(expr.else)
		}
	}
	a.exprs[id] = Expr(MarkExpr{
		pos:  expr.pos_bug()
		kind: .deleted
	})
}

// delete_stmt replaces `stmts` slot `id` (and any children) with `MarkExpr{kind: .deleted}` / `MarkStmt{kind: .deleted}` nodes.
pub fn (mut a AST) delete_stmt(id StmtId) {
	if id == c_nothing {
		return
	}
	stmt := a.stmt(id)
	match stmt {
		ErrorStmt, BreakStmt, ContinueStmt, SemicolonStmt, AliasDeclStmt, MarkStmt {}
		AssertStmt, PrintStmt, ExprStmt, ReturnStmt {
			a.delete_expr(stmt.expr)
		}
		BlockStmt {
			for child_id in stmt.body {
				a.delete_stmt(child_id)
			}
		}
		DeclStmt {
			a.delete_expr(stmt.value)
		}
		ForStmt {
			a.delete_stmt(stmt.init)
			a.delete_expr(stmt.cond)
			a.delete_expr(stmt.incr)
			a.delete_stmt(stmt.body)
		}
		UnionOrStructDeclStmt {
			for field in stmt.fields {
				a.delete_expr(field.default)
			}
		}
		EnumDeclStmt {
			for field in stmt.fields {
				a.delete_expr(field.value)
			}
		}
		CompTimeStmt {
			a.delete_stmt(stmt.stmt)
		}
		ImportStmt {
			a.delete_expr(stmt.source)
		}
		ContextPushStmt {
			a.delete_stmt(stmt.body)
		}
		DeferStmt {
			a.delete_stmt(stmt.body)
		}
	}
	a.stmts[id] = Stmt(MarkStmt{
		pos:  stmt.pos
		kind: .deleted
	})
}

pub fn (mut a AST) error(msg string, error_config w.WErrorConfig) {
	a.errors << w.make_error(.ast, msg, error_config)
}

pub fn error_stmt(hint string) Stmt {
	return ErrorStmt{
		value: w.make_error(.ast, 'undefined statement',
			details: w.Details{
				text: hint
			}
		)
	}
}

pub fn error_expr(hint string) Expr {
	return ErrorExpr{
		value: w.make_error(.ast, 'undefined expression',
			details: w.Details{
				text: hint
			}
		)
	}
}

// copy_expr_from copies expr (+ children) from `src_id` in `src` into `a`.
pub fn (mut a AST) copy_expr_from(src &AST, src_id ExprId) ExprId {
	if src_id == c_nothing {
		return c_nothing
	}
	expr := src.expr(src_id)
	return match expr {
		ErrorExpr, NilExpr, BasicLitExpr, IdentExpr, ContextExpr, EnumValueExpr, CompTimeConstExpr,
		MarkExpr {
			a.make_expr(expr)
		}
		UnionOrStructInitExpr {
			mut fields := []KeyValueExpr{cap: expr.fields.len}
			for kv in expr.fields {
				fields << KeyValueExpr{
					key:   a.copy_expr_from(src, kv.key)
					value: a.copy_expr_from(src, kv.value)
				}
			}
			a.make_expr(UnionOrStructInitExpr{
				...expr
				fields: fields
			})
		}
		ArrayInitExpr {
			mut exprs := []ExprId{cap: expr.exprs.len}
			for eid in expr.exprs {
				exprs << a.copy_expr_from(src, eid)
			}
			a.make_expr(ArrayInitExpr{
				...expr
				exprs:     exprs
				init:      a.copy_expr_from(src, expr.init)
				cap:       a.copy_expr_from(src, expr.cap)
				len:       a.copy_expr_from(src, expr.len)
				allocator: a.copy_expr_from(src, expr.allocator)
			})
		}
		MapInitExpr {
			mut kvs := []KeyValueExpr{cap: expr.kv_exprs.len}
			for kv in expr.kv_exprs {
				kvs << KeyValueExpr{
					key:   a.copy_expr_from(src, kv.key)
					value: a.copy_expr_from(src, kv.value)
				}
			}
			a.make_expr(MapInitExpr{
				...expr
				kv_exprs:  kvs
				allocator: a.copy_expr_from(src, expr.allocator)
			})
		}
		InfixExpr {
			a.make_expr(InfixExpr{
				...expr
				left:  a.copy_expr_from(src, expr.left)
				right: a.copy_expr_from(src, expr.right)
			})
		}
		AssignExpr {
			a.make_expr(AssignExpr{
				...expr
				left:  a.copy_expr_from(src, expr.left)
				right: a.copy_expr_from(src, expr.right)
			})
		}
		PrefixExpr {
			a.make_expr(PrefixExpr{
				...expr
				right: a.copy_expr_from(src, expr.right)
			})
		}
		CallExpr {
			mut args := []ExprId{cap: expr.args.len}
			for arg_id in expr.args {
				args << a.copy_expr_from(src, arg_id)
			}
			a.make_expr(CallExpr{
				...expr
				callee:   a.copy_expr_from(src, expr.callee)
				args:     args
				or_block: a.copy_stmt_from(src, expr.or_block)
			})
		}
		IndexExpr {
			a.make_expr(IndexExpr{
				...expr
				left:  a.copy_expr_from(src, expr.left)
				index: a.copy_expr_from(src, expr.index)
			})
		}
		MemberExpr {
			a.make_expr(MemberExpr{
				...expr
				left: a.copy_expr_from(src, expr.left)
			})
		}
		GroupExpr {
			a.make_expr(GroupExpr{
				...expr
				expr: a.copy_expr_from(src, expr.expr)
			})
		}
		CompTimeExpr {
			a.make_expr(CompTimeExpr{
				...expr
				expr: a.copy_expr_from(src, expr.expr)
			})
		}
		CastExpr {
			a.make_expr(CastExpr{
				...expr
				expr: a.copy_expr_from(src, expr.expr)
			})
		}
		FnExpr {
			a.make_expr(FnExpr{
				...expr
				body: a.copy_stmt_from(src, expr.body)
			})
		}
		IfExpr {
			mut elifs := []ElseIf{cap: expr.elseif.len}
			for elif in expr.elseif {
				elifs << ElseIf{
					...elif
					cond: a.copy_expr_from(src, elif.cond)
					body: a.copy_stmt_from(src, elif.body)
				}
			}
			a.make_expr(IfExpr{
				...expr
				match_expr: a.copy_expr_from(src, expr.match_expr)
				cond:       a.copy_expr_from(src, expr.cond)
				body:       a.copy_stmt_from(src, expr.body)
				elseif:     elifs
				else:       a.copy_stmt_from(src, expr.else)
			})
		}
	}
}

// copy_stmt_from copies stmt (+ children) from `src_id` in `src` into `a`.
pub fn (mut a AST) copy_stmt_from(src &AST, src_id StmtId) StmtId {
	if src_id == c_nothing {
		return c_nothing
	}
	stmt := src.stmt(src_id)
	return match stmt {
		ErrorStmt, BreakStmt, ContinueStmt, SemicolonStmt, AliasDeclStmt, MarkStmt {
			a.make_stmt(stmt)
		}
		AssertStmt {
			a.make_stmt(AssertStmt{
				...stmt
				expr: a.copy_expr_from(src, stmt.expr)
			})
		}
		PrintStmt {
			a.make_stmt(PrintStmt{
				...stmt
				expr: a.copy_expr_from(src, stmt.expr)
			})
		}
		ExprStmt {
			a.make_stmt(ExprStmt{
				...stmt
				expr: a.copy_expr_from(src, stmt.expr)
			})
		}
		ReturnStmt {
			a.make_stmt(ReturnStmt{
				...stmt
				expr: a.copy_expr_from(src, stmt.expr)
			})
		}
		BlockStmt {
			mut body := []StmtId{cap: stmt.body.len}
			for child_id in stmt.body {
				body << a.copy_stmt_from(src, child_id)
			}
			a.make_stmt(BlockStmt{
				...stmt
				body: body
			})
		}
		DeclStmt {
			a.make_stmt(DeclStmt{
				...stmt
				value: a.copy_expr_from(src, stmt.value)
			})
		}
		ForStmt {
			a.make_stmt(ForStmt{
				...stmt
				init: a.copy_stmt_from(src, stmt.init)
				cond: a.copy_expr_from(src, stmt.cond)
				incr: a.copy_expr_from(src, stmt.incr)
				body: a.copy_stmt_from(src, stmt.body)
			})
		}
		UnionOrStructDeclStmt {
			mut fields := stmt.fields.clone()
			for idx in 0 .. fields.len {
				fields[idx].default = a.copy_expr_from(src, fields[idx].default)
			}
			a.make_stmt(UnionOrStructDeclStmt{
				...stmt
				fields: fields
			})
		}
		EnumDeclStmt {
			mut fields := stmt.fields.clone()
			for idx in 0 .. fields.len {
				fields[idx].value = a.copy_expr_from(src, fields[idx].value)
			}
			a.make_stmt(EnumDeclStmt{
				...stmt
				fields: fields
			})
		}
		CompTimeStmt {
			a.make_stmt(CompTimeStmt{
				...stmt
				stmt: a.copy_stmt_from(src, stmt.stmt)
			})
		}
		ImportStmt {
			a.make_stmt(ImportStmt{
				...stmt
				source: a.copy_expr_from(src, stmt.source)
			})
		}
		ContextPushStmt {
			a.make_stmt(ContextPushStmt{
				...stmt
				body: a.copy_stmt_from(src, stmt.body)
			})
		}
		DeferStmt {
			a.make_stmt(DeferStmt{
				...stmt
				body: a.copy_stmt_from(src, stmt.body)
			})
		}
	}
}
