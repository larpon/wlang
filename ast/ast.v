// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module ast

import w
import w.types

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

	comments       []Comment      // In source order
	stmt_end_lines map[StmtId]int // (`.fmt`) line of statement's last token
}

// stmt_end_line returns the source line of the last token of statement `id`, or `default_line` if it is not known.
pub fn (a &AST) stmt_end_line(id StmtId, default_line int) int {
	return a.stmt_end_lines[id] or { default_line }
}

pub fn (mut a AST) init_pools() {
	a.exprs << Expr(ErrorExpr{})
	a.stmts << Stmt(ErrorStmt{})
}

pub fn (a &AST) node_count() int {
	return a.exprs.len + a.stmts.len
}

pub fn (mut a AST) free() {
	unsafe {
		// TODO: can/should these be "deep" freed?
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

pub fn (a &AST) lookup_ident(ident string, cfg LookupIdentConfig) ?Expr {
	for id in a.body {
		if expr := a.stmt(id).lookup_ident(a, ident, cfg) {
			return expr
		}
	}
	return none
}

// module_ident returns the ident of the module, if the AST is a module, `''` otherwise.
pub fn (a &AST) module_ident() string {
	if a.type != .module || !a.scope_id.contains('.') {
		return ''
	}
	return a.scope_id.all_after_last('.')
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
				...e
				poly_args: e.poly_args.offset(expr_off)
				fields:    fields
			})
		}
		ArrayInitExpr {
			Expr(ArrayInitExpr{
				...e
				type:      e.type.offset(expr_off)
				exprs:     e.exprs.map(it.offset(expr_off))
				init:      e.init.offset(expr_off)
				cap:       e.cap.offset(expr_off)
				len:       e.len.offset(expr_off)
				allocator: e.allocator.offset(expr_off)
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
				...e
				key_type:   e.key_type.offset(expr_off)
				value_type: e.value_type.offset(expr_off)
				kv_exprs:   kv_exprs
				allocator:  e.allocator.offset(expr_off)
			})
		}
		InfixExpr {
			Expr(InfixExpr{
				...e
				left:  e.left.offset(expr_off)
				right: e.right.offset(expr_off)
			})
		}
		PrefixExpr {
			Expr(PrefixExpr{
				...e
				right: e.right.offset(expr_off)
			})
		}
		AssignExpr {
			Expr(AssignExpr{
				...e
				left:  e.left.offset(expr_off)
				right: e.right.offset(expr_off)
			})
		}
		CallExpr {
			Expr(CallExpr{
				...e
				poly_args:   e.poly_args.offset(expr_off)
				thread_type: types.opt_type(types.offset_opt(e.thread_type.get(), expr_off))
				callee:      e.callee.offset(expr_off)
				args:        e.args.map(it.offset(expr_off))
				or_block:    e.or_block.offset(stmt_off)
			})
		}
		IndexExpr {
			Expr(IndexExpr{
				...e
				left:     e.left.offset(expr_off)
				index:    e.index.offset(expr_off)
				or_block: e.or_block.offset(stmt_off)
			})
		}
		MemberExpr {
			Expr(MemberExpr{
				...e
				left:      e.left.offset(expr_off)
				dyn_ident: e.dyn_ident.offset(expr_off)
			})
		}
		GroupExpr {
			Expr(GroupExpr{
				...e
				expr: e.expr.offset(expr_off)
			})
		}
		FnExpr {
			mut params := []FnParameter{cap: e.params.len}
			for param in e.params {
				params << FnParameter{
					...param
					type: param.type.offset(expr_off)
				}
			}
			Expr(FnExpr{
				...e
				params:      params
				return_type: types.opt_type(types.offset_opt(e.return_type.get(), expr_off))
				body:        e.body.offset(stmt_off)
				modify_body: e.modify_body.offset(stmt_off)
			})
		}
		CompTimeExpr {
			Expr(CompTimeExpr{
				...e
				poly_args: e.poly_args.offset(expr_off)
				expr:      e.expr.offset(expr_off)
			})
		}
		CastExpr {
			Expr(CastExpr{
				...e
				type: e.type.offset(expr_off)
				expr: e.expr.offset(expr_off)
			})
		}
		IfExpr {
			mut elseifs := []ElseIf{cap: e.elseif.len}
			for el in e.elseif {
				mut prelude := []StmtId{cap: el.prelude.len}
				for sid in el.prelude {
					prelude << sid.offset(stmt_off)
				}
				elseifs << ElseIf{
					...el
					prelude: prelude
					cond:    el.cond.offset(expr_off)
					body:    el.body.offset(stmt_off)
				}
			}
			Expr(IfExpr{
				...e
				match_expr: e.match_expr.offset(expr_off)
				cond:       e.cond.offset(expr_off)
				body:       e.body.offset(stmt_off)
				elseif:     elseifs
				else:       e.else.offset(stmt_off)
			})
		}
		StringInterLitExpr {
			Expr(StringInterLitExpr{
				...e
				expr_ids: e.expr_ids.map(it.offset(expr_off))
				at_expr:  e.at_expr.offset(expr_off)
			})
		}
		ChanExpr {
			mut branches := []SelectBranch{cap: e.branches.len}
			for b in e.branches {
				branches << SelectBranch{
					...b
					left: b.left.offset(expr_off)
					expr: b.expr.offset(expr_off)
					body: b.body.offset(stmt_off)
				}
			}
			Expr(ChanExpr{
				...e
				cap:      e.cap.offset(expr_off)
				left:     e.left.offset(expr_off)
				right:    e.right.offset(expr_off)
				or_block: e.or_block.offset(stmt_off)
				branches: branches
			})
		}
		// NOTE: keep exhaustive
		ErrorExpr, NilExpr, BasicLitExpr, IdentExpr, ContextExpr, EnumValueExpr, CompTimeConstExpr,
		MarkExpr {
			e
		}
	}
}

fn offset_stmt(s Stmt, expr_off u32, stmt_off u32) Stmt {
	return match s {
		AssertStmt {
			Stmt(AssertStmt{
				...s
				expr:    s.expr.offset(expr_off)
				message: s.message.offset(expr_off)
			})
		}
		PrintStmt {
			Stmt(PrintStmt{
				...s
				expr: s.expr.offset(expr_off)
			})
		}
		BlockStmt {
			Stmt(BlockStmt{
				...s
				body: s.body.map(it.offset(stmt_off))
			})
		}
		ExprStmt {
			Stmt(ExprStmt{
				...s
				expr: s.expr.offset(expr_off)
			})
		}
		DeclStmt {
			Stmt(DeclStmt{
				...s
				type_hint: s.type_hint.offset(expr_off)
				value:     s.value.offset(expr_off)
			})
		}
		ForStmt {
			mut prelude := []StmtId{cap: s.prelude.len}
			for sid in s.prelude {
				prelude << sid.offset(stmt_off)
			}
			Stmt(ForStmt{
				...s
				init:    s.init.offset(stmt_off)
				prelude: prelude
				cond:    s.cond.offset(expr_off)
				incr:    s.incr.offset(expr_off)
				body:    s.body.offset(stmt_off)
			})
		}
		ReturnStmt {
			Stmt(ReturnStmt{
				...s
				expr: s.expr.offset(expr_off)
			})
		}
		UnionOrStructDeclStmt {
			mut fields := []StructField{cap: s.fields.len}
			for f in s.fields {
				mut field_attributes := f.attributes
				for idx in 0 .. field_attributes.len {
					field_attributes[idx] = Attribute{
						ident: field_attributes[idx].ident
						value: field_attributes[idx].value.offset(expr_off)
					}
				}
				fields << StructField{
					...f
					type:       f.type.offset(expr_off)
					default:    f.default.offset(expr_off)
					attributes: field_attributes
				}
			}
			mut attributes := s.attributes
			for idx in 0 .. attributes.len {
				attributes[idx] = Attribute{
					ident: attributes[idx].ident
					value: attributes[idx].value.offset(expr_off)
				}
			}
			Stmt(UnionOrStructDeclStmt{
				...s
				fields:     fields
				attributes: attributes
			})
		}
		CompTimeStmt {
			Stmt(CompTimeStmt{
				...s
				stmt: s.stmt.offset(stmt_off)
			})
		}
		ContextPushStmt {
			Stmt(ContextPushStmt{
				...s
				body: s.body.offset(stmt_off)
			})
		}
		DeferStmt {
			Stmt(DeferStmt{
				...s
				body: s.body.offset(stmt_off)
			})
		}
		EnumDeclStmt {
			mut fields := []EnumField{cap: s.fields.len}
			for f in s.fields {
				fields << EnumField{
					...f
					value: f.value.offset(expr_off)
				}
			}
			mut attributes := s.attributes
			for idx in 0 .. attributes.len {
				attributes[idx] = Attribute{
					ident: attributes[idx].ident
					value: attributes[idx].value.offset(expr_off)
				}
			}
			Stmt(EnumDeclStmt{
				...s
				fields:     fields
				attributes: attributes
			})
		}
		// NOTE: keep exhaustive
		AliasDeclStmt {
			Stmt(AliasDeclStmt{
				...s
				target_type: s.target_type.offset(expr_off)
			})
		}
		ErrorStmt, BreakStmt, ContinueStmt, SemicolonStmt, CBlockStmt, ImportStmt, MarkStmt {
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
		StringInterLitExpr {
			for eid in expr.expr_ids {
				a.delete_expr(eid)
			}
			a.delete_expr(expr.at_expr)
		}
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
			a.delete_stmt(expr.or_block)
		}
		IndexExpr {
			a.delete_expr(expr.left)
			a.delete_expr(expr.index)
			a.delete_stmt(expr.or_block)
		}
		MemberExpr {
			a.delete_expr(expr.left)
			a.delete_expr(expr.dyn_ident)
		}
		GroupExpr, CompTimeExpr, CastExpr {
			a.delete_expr(expr.expr)
		}
		FnExpr {
			a.delete_stmt(expr.body)
			a.delete_stmt(expr.modify_body)
		}
		IfExpr {
			a.delete_expr(expr.match_expr)
			a.delete_expr(expr.cond)
			a.delete_stmt(expr.body)
			for elif in expr.elseif {
				for sid in elif.prelude {
					a.delete_stmt(sid)
				}
				a.delete_expr(elif.cond)
				a.delete_stmt(elif.body)
			}
			a.delete_stmt(expr.else)
		}
		ChanExpr {
			a.delete_expr(expr.cap)
			a.delete_expr(expr.left)
			a.delete_expr(expr.right)
			a.delete_stmt(expr.or_block)
			for b in expr.branches {
				a.delete_expr(b.left)
				a.delete_expr(b.expr)
				a.delete_stmt(b.body)
			}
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
		ErrorStmt, BreakStmt, ContinueStmt, SemicolonStmt, AliasDeclStmt, CBlockStmt, ImportStmt,
		MarkStmt {}
		AssertStmt {
			a.delete_expr(stmt.expr)
			a.delete_expr(stmt.message)
		}
		PrintStmt, ExprStmt, ReturnStmt {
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
			for sid in stmt.prelude {
				a.delete_stmt(sid)
			}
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
		ChanExpr {
			mut branches := []SelectBranch{cap: expr.branches.len}
			for b in expr.branches {
				branches << SelectBranch{
					...b
					left: a.copy_expr_from(src, b.left)
					expr: a.copy_expr_from(src, b.expr)
					body: a.copy_stmt_from(src, b.body)
				}
			}
			a.make_expr(ChanExpr{
				...expr
				cap:      a.copy_expr_from(src, expr.cap)
				left:     a.copy_expr_from(src, expr.left)
				right:    a.copy_expr_from(src, expr.right)
				or_block: a.copy_stmt_from(src, expr.or_block)
				branches: branches
			})
		}
		StringInterLitExpr {
			a.make_expr(StringInterLitExpr{
				...expr
				expr_ids: expr.expr_ids.map(a.copy_expr_from(src, it))
				at_expr:  a.copy_expr_from(src, expr.at_expr)
			})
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
				left:     a.copy_expr_from(src, expr.left)
				index:    a.copy_expr_from(src, expr.index)
				or_block: a.copy_stmt_from(src, expr.or_block)
			})
		}
		MemberExpr {
			a.make_expr(MemberExpr{
				...expr
				left:      a.copy_expr_from(src, expr.left)
				dyn_ident: a.copy_expr_from(src, expr.dyn_ident)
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
				body:        a.copy_stmt_from(src, expr.body)
				modify_body: a.copy_stmt_from(src, expr.modify_body)
			})
		}
		IfExpr {
			mut elifs := []ElseIf{cap: expr.elseif.len}
			for elif in expr.elseif {
				mut prelude := []StmtId{cap: elif.prelude.len}
				for sid in elif.prelude {
					prelude << a.copy_stmt_from(src, sid)
				}
				elifs << ElseIf{
					...elif
					prelude: prelude
					cond:    a.copy_expr_from(src, elif.cond)
					body:    a.copy_stmt_from(src, elif.body)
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
		ErrorStmt, BreakStmt, ContinueStmt, SemicolonStmt, AliasDeclStmt, CBlockStmt, ImportStmt,
		MarkStmt {
			a.make_stmt(stmt)
		}
		AssertStmt {
			a.make_stmt(AssertStmt{
				...stmt
				expr:    a.copy_expr_from(src, stmt.expr)
				message: a.copy_expr_from(src, stmt.message)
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
			mut prelude := []StmtId{cap: stmt.prelude.len}
			for sid in stmt.prelude {
				prelude << a.copy_stmt_from(src, sid)
			}
			a.make_stmt(ForStmt{
				...stmt
				init:    a.copy_stmt_from(src, stmt.init)
				prelude: prelude
				cond:    a.copy_expr_from(src, stmt.cond)
				incr:    a.copy_expr_from(src, stmt.incr)
				body:    a.copy_stmt_from(src, stmt.body)
			})
		}
		UnionOrStructDeclStmt {
			mut fields := stmt.fields.clone()
			for idx in 0 .. fields.len {
				fields[idx].default = a.copy_expr_from(src, fields[idx].default)
				mut field_attributes := fields[idx].attributes
				for aidx in 0 .. field_attributes.len {
					field_attributes[aidx] = Attribute{
						ident: field_attributes[aidx].ident
						value: a.copy_expr_from(src, field_attributes[aidx].value)
					}
				}
				fields[idx].attributes = field_attributes
			}
			mut attributes := stmt.attributes
			for idx in 0 .. attributes.len {
				attributes[idx] = Attribute{
					ident: attributes[idx].ident
					value: a.copy_expr_from(src, attributes[idx].value)
				}
			}
			a.make_stmt(UnionOrStructDeclStmt{
				...stmt
				fields:     fields
				attributes: attributes
			})
		}
		EnumDeclStmt {
			mut fields := stmt.fields.clone()
			for idx in 0 .. fields.len {
				fields[idx].value = a.copy_expr_from(src, fields[idx].value)
			}
			mut attributes := stmt.attributes
			for idx in 0 .. attributes.len {
				attributes[idx] = Attribute{
					ident: attributes[idx].ident
					value: a.copy_expr_from(src, attributes[idx].value)
				}
			}
			a.make_stmt(EnumDeclStmt{
				...stmt
				fields:     fields
				attributes: attributes
			})
		}
		CompTimeStmt {
			a.make_stmt(CompTimeStmt{
				...stmt
				stmt: a.copy_stmt_from(src, stmt.stmt)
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

// collect_idents_in_expr appends the id of every `IdentExpr` of `id` (+ children) to `out`.
pub fn (a &AST) collect_idents_in_expr(id ExprId, mut out []ExprId) {
	if id == c_nothing {
		return
	}
	expr := a.expr(id)
	match expr {
		IdentExpr {
			out << id
		}
		ErrorExpr, NilExpr, BasicLitExpr, ContextExpr, EnumValueExpr, CompTimeConstExpr, MarkExpr {}
		ChanExpr {
			for b in expr.branches {
				a.collect_idents_in_expr(b.left, mut out)
				a.collect_idents_in_expr(b.expr, mut out)
				a.collect_idents_in_stmt(b.body, mut out)
			}
			a.collect_idents_in_expr(expr.cap, mut out)
			a.collect_idents_in_expr(expr.left, mut out)
			a.collect_idents_in_expr(expr.right, mut out)
			a.collect_idents_in_stmt(expr.or_block, mut out)
		}
		StringInterLitExpr {
			for eid in expr.expr_ids {
				a.collect_idents_in_expr(eid, mut out)
			}
			a.collect_idents_in_expr(expr.at_expr, mut out)
		}
		UnionOrStructInitExpr {
			for kv in expr.fields {
				a.collect_idents_in_expr(kv.key, mut out)
				a.collect_idents_in_expr(kv.value, mut out)
			}
		}
		ArrayInitExpr {
			for eid in expr.exprs {
				a.collect_idents_in_expr(eid, mut out)
			}
			a.collect_idents_in_expr(expr.init, mut out)
			a.collect_idents_in_expr(expr.cap, mut out)
			a.collect_idents_in_expr(expr.len, mut out)
			a.collect_idents_in_expr(expr.allocator, mut out)
		}
		MapInitExpr {
			for kv in expr.kv_exprs {
				a.collect_idents_in_expr(kv.key, mut out)
				a.collect_idents_in_expr(kv.value, mut out)
			}
			a.collect_idents_in_expr(expr.allocator, mut out)
		}
		InfixExpr {
			a.collect_idents_in_expr(expr.left, mut out)
			a.collect_idents_in_expr(expr.right, mut out)
		}
		AssignExpr {
			a.collect_idents_in_expr(expr.left, mut out)
			a.collect_idents_in_expr(expr.right, mut out)
		}
		PrefixExpr {
			a.collect_idents_in_expr(expr.right, mut out)
		}
		CallExpr {
			a.collect_idents_in_expr(expr.callee, mut out)
			for arg_id in expr.args {
				a.collect_idents_in_expr(arg_id, mut out)
			}
			a.collect_idents_in_stmt(expr.or_block, mut out)
		}
		IndexExpr {
			a.collect_idents_in_expr(expr.left, mut out)
			a.collect_idents_in_expr(expr.index, mut out)
			a.collect_idents_in_stmt(expr.or_block, mut out)
		}
		MemberExpr {
			a.collect_idents_in_expr(expr.left, mut out)
			a.collect_idents_in_expr(expr.dyn_ident, mut out)
		}
		GroupExpr {
			a.collect_idents_in_expr(expr.expr, mut out)
		}
		CompTimeExpr {
			a.collect_idents_in_expr(expr.expr, mut out)
		}
		CastExpr {
			a.collect_idents_in_expr(expr.expr, mut out)
		}
		FnExpr {
			a.collect_idents_in_stmt(expr.body, mut out)
			a.collect_idents_in_stmt(expr.modify_body, mut out)
		}
		IfExpr {
			for elif in expr.elseif {
				for sid in elif.prelude {
					a.collect_idents_in_stmt(sid, mut out)
				}
				a.collect_idents_in_expr(elif.cond, mut out)
				a.collect_idents_in_stmt(elif.body, mut out)
			}
			a.collect_idents_in_expr(expr.match_expr, mut out)
			a.collect_idents_in_expr(expr.cond, mut out)
			a.collect_idents_in_stmt(expr.body, mut out)
			a.collect_idents_in_stmt(expr.else, mut out)
		}
	}
}

// collect_idents_in_stmt appends the id of every `IdentExpr` of `id` (+ children) to `out`.
pub fn (a &AST) collect_idents_in_stmt(id StmtId, mut out []ExprId) {
	if id == c_nothing {
		return
	}
	stmt := a.stmt(id)
	match stmt {
		ErrorStmt, BreakStmt, ContinueStmt, SemicolonStmt, AliasDeclStmt, CBlockStmt, ImportStmt,
		MarkStmt {}
		AssertStmt {
			a.collect_idents_in_expr(stmt.expr, mut out)
			a.collect_idents_in_expr(stmt.message, mut out)
		}
		PrintStmt {
			a.collect_idents_in_expr(stmt.expr, mut out)
		}
		ExprStmt {
			a.collect_idents_in_expr(stmt.expr, mut out)
		}
		ReturnStmt {
			a.collect_idents_in_expr(stmt.expr, mut out)
		}
		BlockStmt {
			for child_id in stmt.body {
				a.collect_idents_in_stmt(child_id, mut out)
			}
		}
		DeclStmt {
			a.collect_idents_in_expr(stmt.value, mut out)
		}
		ForStmt {
			a.collect_idents_in_stmt(stmt.init, mut out)
			for sid in stmt.prelude {
				a.collect_idents_in_stmt(sid, mut out)
			}
			a.collect_idents_in_expr(stmt.cond, mut out)
			a.collect_idents_in_expr(stmt.incr, mut out)
			a.collect_idents_in_stmt(stmt.body, mut out)
		}
		UnionOrStructDeclStmt {
			for field in stmt.fields {
				a.collect_idents_in_expr(field.default, mut out)
				for attr in field.attributes {
					a.collect_idents_in_expr(attr.value, mut out)
				}
			}
			for attr in stmt.attributes {
				a.collect_idents_in_expr(attr.value, mut out)
			}
		}
		EnumDeclStmt {
			for field in stmt.fields {
				a.collect_idents_in_expr(field.value, mut out)
			}
			for attr in stmt.attributes {
				a.collect_idents_in_expr(attr.value, mut out)
			}
		}
		CompTimeStmt {
			a.collect_idents_in_stmt(stmt.stmt, mut out)
		}
		ContextPushStmt {
			a.collect_idents_in_stmt(stmt.body, mut out)
		}
		DeferStmt {
			a.collect_idents_in_stmt(stmt.body, mut out)
		}
	}
}

pub fn is_simple_init_expr(code_ast &AST, id ExprId) bool {
	e := code_ast.expr(id)
	return match e {
		NilExpr, BasicLitExpr, EnumValueExpr, CompTimeConstExpr {
			true
		}
		CastExpr {
			is_simple_init_expr(code_ast, e.expr)
		}
		GroupExpr {
			is_simple_init_expr(code_ast, e.expr)
		}
		PrefixExpr {
			is_simple_init_expr(code_ast, e.right)
		}
		InfixExpr {
			is_simple_init_expr(code_ast, e.left) && is_simple_init_expr(code_ast, e.right)
		}
		else {
			false
		}
	}
}

// is_module_init_stmt returns `true` if module statement `id` is a desugared global initializer
pub fn is_module_init_stmt(code_ast &AST, id StmtId) bool {
	stmt := code_ast.stmt(id)
	if stmt is ExprStmt {
		e := code_ast.expr(stmt.expr)
		return e is CallExpr || e is AssignExpr
	}
	return false
}
