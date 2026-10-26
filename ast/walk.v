// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module ast

// child_exprs returns child expressions of `id`.
pub fn (a &AST) child_exprs(id ExprId) []ExprId {
	if id == c_nothing {
		return []
	}
	mut ids := []ExprId{}
	e := a.expr(id)
	match e {
		ErrorExpr, NilExpr, BasicLitExpr, IdentExpr, ContextExpr, EnumValueExpr, CompTimeConstExpr,
		MarkExpr, FnExpr {}
		StringInterLitExpr {
			ids << e.expr_ids
			ids << e.at_expr
		}
		UnionOrStructInitExpr {
			for kv in e.fields {
				ids << kv.key
				ids << kv.value
			}
		}
		ArrayInitExpr {
			ids << e.exprs
			ids << e.init
			ids << e.cap
			ids << e.len
			ids << e.allocator
		}
		MapInitExpr {
			for kv in e.kv_exprs {
				ids << kv.key
				ids << kv.value
			}
			ids << e.allocator
		}
		InfixExpr {
			ids << e.left
			ids << e.right
		}
		PrefixExpr {
			ids << e.right
		}
		AssignExpr {
			ids << e.left
			ids << e.right
		}
		CallExpr {
			ids << e.callee
			ids << e.args
		}
		IndexExpr {
			ids << e.left
			ids << e.index
		}
		MemberExpr {
			ids << e.left
			ids << e.dyn_ident
		}
		GroupExpr {
			ids << e.expr
		}
		CompTimeExpr {
			ids << e.expr
		}
		CastExpr {
			ids << e.expr
		}
		IfExpr {
			ids << e.match_expr
			ids << e.cond
			for ei in e.elseif {
				ids << ei.cond
			}
		}
		ChanExpr {
			ids << e.cap
			ids << e.left
			ids << e.right
			for b in e.branches {
				ids << b.left
				ids << b.expr
			}
		}
	}
	return ids.filter(it != c_nothing)
}

// stmt_exprs returns the expressions of `id`.
pub fn (a &AST) stmt_exprs(id StmtId) []ExprId {
	if id == c_nothing {
		return []
	}
	mut ids := []ExprId{}
	s := a.stmt(id)
	match s {
		ErrorStmt, BlockStmt, BreakStmt, ContinueStmt, AliasDeclStmt, SemicolonStmt, CompTimeStmt,
		CBlockStmt, ImportStmt, ContextPushStmt, DeferStmt, MarkStmt {}
		AssertStmt {
			ids << s.expr
			ids << s.message
		}
		PrintStmt {
			ids << s.expr
		}
		ExprStmt {
			ids << s.expr
		}
		DeclStmt {
			ids << s.value
		}
		ForStmt {
			ids << s.cond
			ids << s.incr
		}
		ReturnStmt {
			ids << s.expr
		}
		UnionOrStructDeclStmt {
			for f in s.fields {
				ids << f.default
			}
		}
		EnumDeclStmt {
			for f in s.fields {
				ids << f.value
			}
		}
	}
	return ids.filter(it != c_nothing)
}

// fn_literals_in returns the fn literals in `id`.
pub fn (a &AST) fn_literals_in(id ExprId) []ExprId {
	mut found := []ExprId{}
	mut todo := [id]
	for todo.len > 0 {
		cur := todo.pop()
		if cur == c_nothing {
			continue
		}
		if a.expr(cur) is FnExpr {
			found << cur
			continue
		}
		todo << a.child_exprs(cur)
	}
	return found
}
