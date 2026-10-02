// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module ast

pub fn (a &AST) clone_deep() AST {
	mut c := AST{
		type:     a.type
		scope_id: a.scope_id
		body:     a.body.clone()
		errors:   a.errors.clone()
		comments: a.comments.clone()
		exprs:    []Expr{cap: a.exprs.len}
		stmts:    []Stmt{cap: a.stmts.len}
	}
	for e in a.exprs {
		c.exprs << clone_expr(e)
	}
	for s in a.stmts {
		c.stmts << clone_stmt(s)
	}
	return c
}

pub fn (mut a AST) free_deep() {
	unsafe {
		for e in a.exprs {
			free_expr_nested(e)
		}
		for s in a.stmts {
			free_stmt_nested(s)
		}
		a.exprs.free()
		a.stmts.free()
		a.body.free()
		a.errors.free()
		a.comments.free()
	}
}

fn clone_expr(e Expr) Expr {
	return match e {
		StringInterLitExpr {
			Expr(StringInterLitExpr{
				...e
				expr_ids: e.expr_ids.clone()
			})
		}
		UnionOrStructInitExpr {
			Expr(UnionOrStructInitExpr{
				...e
				fields: e.fields.clone()
			})
		}
		ArrayInitExpr {
			Expr(ArrayInitExpr{
				...e
				exprs: e.exprs.clone()
			})
		}
		MapInitExpr {
			Expr(MapInitExpr{
				...e
				kv_exprs: e.kv_exprs.clone()
			})
		}
		CallExpr {
			Expr(CallExpr{
				...e
				args: e.args.clone()
			})
		}
		IfExpr {
			mut elseif := []ElseIf{cap: e.elseif.len}
			for ei in e.elseif {
				elseif << ElseIf{
					...ei
					prelude: ei.prelude.clone()
				}
			}
			Expr(IfExpr{
				...e
				elseif: elseif
			})
		}
		// NOTE: keep exhaustive
		ErrorExpr, NilExpr, BasicLitExpr, IdentExpr, InfixExpr, PrefixExpr, AssignExpr, IndexExpr,
		MemberExpr, GroupExpr, FnExpr, CompTimeExpr, ContextExpr, EnumValueExpr, CompTimeConstExpr,
		CastExpr, MarkExpr {
			e
		}
		ChanExpr {
			Expr(ChanExpr{
				...e
				branches: e.branches.clone()
			})
		}
	}
}

fn clone_stmt(s Stmt) Stmt {
	return match s {
		BlockStmt {
			Stmt(BlockStmt{
				...s
				body: s.body.clone()
			})
		}
		UnionOrStructDeclStmt {
			Stmt(UnionOrStructDeclStmt{
				...s
				fields: s.fields.clone()
			})
		}
		EnumDeclStmt {
			Stmt(EnumDeclStmt{
				...s
				fields: s.fields.clone()
			})
		}
		ForStmt {
			Stmt(ForStmt{
				...s
				prelude: s.prelude.clone()
			})
		}
		// NOTE: keep exhaustive
		AssertStmt, PrintStmt, ExprStmt, DeclStmt, ReturnStmt, CompTimeStmt, ImportStmt,
		ContextPushStmt, DeferStmt, ErrorStmt, BreakStmt, ContinueStmt, AliasDeclStmt,
		SemicolonStmt, CBlockStmt, MarkStmt {
			s
		}
	}
}

@[unsafe]
fn free_expr_nested(e Expr) {
	unsafe {
		match e {
			StringInterLitExpr {
				e.expr_ids.free()
			}
			UnionOrStructInitExpr {
				e.fields.free()
			}
			ArrayInitExpr {
				e.exprs.free()
			}
			MapInitExpr {
				e.kv_exprs.free()
			}
			CallExpr {
				e.args.free()
			}
			IfExpr {
				for ei in e.elseif {
					ei.prelude.free()
				}
				e.elseif.free()
			}
			// NOTE: keep exhaustive
			ErrorExpr, NilExpr, BasicLitExpr, IdentExpr, InfixExpr, PrefixExpr, AssignExpr,
			IndexExpr, MemberExpr, GroupExpr, FnExpr, CompTimeExpr, ContextExpr, EnumValueExpr,
			CompTimeConstExpr, CastExpr, MarkExpr {}
			ChanExpr {
				e.branches.free()
			}
		}
	}
}

@[unsafe]
fn free_stmt_nested(s Stmt) {
	unsafe {
		match s {
			BlockStmt {
				s.body.free()
			}
			UnionOrStructDeclStmt {
				s.fields.free()
			}
			EnumDeclStmt {
				s.fields.free()
			}
			ForStmt {
				s.prelude.free()
			}
			// NOTE: keep exhaustive
			AssertStmt, PrintStmt, ExprStmt, DeclStmt, ReturnStmt, CompTimeStmt, ImportStmt,
			ContextPushStmt, DeferStmt, ErrorStmt, BreakStmt, ContinueStmt, AliasDeclStmt,
			SemicolonStmt, CBlockStmt, MarkStmt {}
		}
	}
}
