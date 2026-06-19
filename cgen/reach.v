// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cgen

import w.ast

// TODO: this should all be replaced / reused? in CAT so only a trimmed/lean AST is emitted by CAT finalize
fn (mut g Gen) compute_reachable(main_ast &ast.AST) {
	mut work := []string{}

	for k, d in g.fn_defs {
		if d.fe.ident == w_main_ident {
			work << k
		}
	}

	for _, ai in g.all_asts {
		unsafe {
			g.a = ai
		}
		is_main := ai == main_ast
		for sid in ai.body {
			st := ai.stmt(sid)
			match st {
				ast.DeclStmt {
					val := ai.expr(st.value)
					if val !is ast.FnExpr {
						g.cur_scope = st.scope_id
						g.collect_stmt_refs(mut work, sid)
					}
				}
				ast.UnionOrStructDeclStmt, ast.EnumDeclStmt, ast.AliasDeclStmt, ast.MarkStmt,
				ast.SemicolonStmt {}
				else {
					if is_main {
						g.cur_scope = ai.scope_id
						g.collect_stmt_refs(mut work, sid)
					}
				}
			}
		}
	}

	for work.len > 0 {
		key := work.pop()
		if g.reachable[key] {
			continue
		}
		g.reachable[key] = true
		d := g.fn_defs[key] or { continue }
		unsafe {
			g.a = g.all_asts[d.ai]
		}
		g.cur_scope = key
		g.collect_stmt_refs(mut work, d.fe.body)
	}
}

const w_main_ident = 'main'

fn (mut g Gen) collect_stmt_refs(mut work []string, id ast.StmtId) {
	if id == ast.c_nothing {
		return
	}
	st := g.a.stmt(id)
	match st {
		ast.BlockStmt {
			for sid in st.body {
				g.collect_stmt_refs(mut work, sid)
			}
		}
		ast.DeclStmt {
			g.collect_expr_refs(mut work, st.value)
		}
		ast.ExprStmt, ast.AssertStmt, ast.PrintStmt, ast.ReturnStmt {
			g.collect_expr_refs(mut work, st.expr)
		}
		ast.ForStmt {
			g.collect_stmt_refs(mut work, st.init)
			g.collect_expr_refs(mut work, st.cond)
			g.collect_expr_refs(mut work, st.incr)
			g.collect_stmt_refs(mut work, st.body)
		}
		ast.ContextPushStmt {
			g.collect_stmt_refs(mut work, st.body)
		}
		ast.DeferStmt {
			g.collect_stmt_refs(mut work, st.body)
		}
		else {}
	}
}

fn (mut g Gen) collect_expr_refs(mut work []string, id ast.ExprId) {
	if id == ast.c_nothing {
		return
	}
	e := g.a.expr(id)
	match e {
		ast.IdentExpr {
			if key := g.resolve_fn_key(e.value, e.scope_id) {
				work << key
			}
		}
		ast.CallExpr {
			callee := g.a.expr(e.callee)
			if callee is ast.IdentExpr {
				if key := g.resolve_fn_key(callee.value, callee.scope_id) {
					work << key
				}
			} else if callee is ast.MemberExpr {
				if key := g.member_call_key(callee) {
					work << key
				}
				g.collect_expr_refs(mut work, callee.left)
			} else {
				g.collect_expr_refs(mut work, e.callee)
			}
			for arg in e.args {
				g.collect_expr_refs(mut work, arg)
			}
			g.collect_stmt_refs(mut work, e.or_block)
		}
		ast.MemberExpr {
			g.collect_expr_refs(mut work, e.left)
		}
		ast.InfixExpr {
			g.collect_expr_refs(mut work, e.left)
			g.collect_expr_refs(mut work, e.right)

			// TODO: fix string concatenation...
			if e.operator.lexeme == '+' {
				if key := g.str_method_key(e.left) {
					work << key
				}
				if key := g.str_method_key(e.right) {
					work << key
				}
			}
		}
		ast.AssignExpr {
			g.collect_expr_refs(mut work, e.left)
			g.collect_expr_refs(mut work, e.right)
		}
		ast.PrefixExpr {
			g.collect_expr_refs(mut work, e.right)
		}
		ast.GroupExpr, ast.CastExpr, ast.CompTimeExpr {
			g.collect_expr_refs(mut work, e.expr)
		}
		ast.IndexExpr {
			g.collect_expr_refs(mut work, e.left)
			g.collect_expr_refs(mut work, e.index)
		}
		ast.UnionOrStructInitExpr {
			for kv in e.fields {
				g.collect_expr_refs(mut work, kv.value)
			}
		}
		ast.ArrayInitExpr {
			for ex in e.exprs {
				g.collect_expr_refs(mut work, ex)
			}
			g.collect_expr_refs(mut work, e.init)
			g.collect_expr_refs(mut work, e.cap)
			g.collect_expr_refs(mut work, e.len)
			g.collect_expr_refs(mut work, e.allocator)
		}
		ast.MapInitExpr {
			for kv in e.kv_exprs {
				g.collect_expr_refs(mut work, kv.key)
				g.collect_expr_refs(mut work, kv.value)
			}
			g.collect_expr_refs(mut work, e.allocator)
		}
		ast.IfExpr {
			g.collect_expr_refs(mut work, e.match_expr)
			g.collect_expr_refs(mut work, e.cond)
			g.collect_stmt_refs(mut work, e.body)
			for elif in e.elseif {
				g.collect_expr_refs(mut work, elif.cond)
				g.collect_stmt_refs(mut work, elif.body)
			}
			g.collect_stmt_refs(mut work, e.else)
		}
		else {}
	}
}
