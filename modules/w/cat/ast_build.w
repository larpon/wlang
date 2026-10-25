// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// AST builder helpers for CAT desugaring (id-threaded port of `cat/ast_build.v`). Where V
// constructs by-value `ast.Expr` variants the port builds pooled `ast.Expr{kind, pos, data}`
// nodes via `make_expr`/`make_stmt`.
$import w
$import w.ast
$import w.token
$import w.types

// Expressions

fn ast_ident(code_ast &ast.Ast, name string, scope_id string, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.Expr{
		kind: .ident
		pos:  pos
		data: ast.ExprData{
			ident: ast.IdentData{value: name, scope_id: scope_id, dyn_ident: ast.c_nothing}
		}
	})
}

fn ast_literal(code_ast &ast.Ast, kind ast.BasicLitKind, value string, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.Expr{
		kind: .basic_lit
		pos:  pos
		data: ast.ExprData{
			lit: ast.BasicLitData{lit_kind: kind, value: value}
		}
	})
}

fn ast_addr_of(code_ast &ast.Ast, inner ast.ExprId, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.Expr{
		kind: .prefix
		pos:  pos
		data: ast.ExprData{
			prefix: ast.PrefixData{operator: token.make(.amp, '&', pos), right: inner}
		}
	})
}

// ast_deref builds `*ident`, the value `ident` points to.
fn ast_deref(code_ast &ast.Ast, ident_name string, scope_id string, pos w.Pos) ast.ExprId {
	return ast_value_deref(code_ast, ast_ident(code_ast, ident_name, scope_id, pos), pos)
}

fn ast_cast(code_ast &ast.Ast, tid types.TypeId, inner ast.ExprId, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.Expr{
		kind: .cast_expr
		pos:  pos
		data: ast.ExprData{
			group: ast.GroupData{left: inner, tid: tid, is_generated: true}
		}
	})
}

// ast_value_deref builds `*inner` (value dereference of a pointer expression).
fn ast_value_deref(code_ast &ast.Ast, inner ast.ExprId, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.Expr{
		kind: .prefix
		pos:  pos
		data: ast.ExprData{
			prefix: ast.PrefixData{operator: token.make(.star, '*', pos), right: inner}
		}
	})
}

// ast_not builds `!inner` (boolean negation).
fn ast_not(code_ast &ast.Ast, inner ast.ExprId, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.Expr{
		kind: .prefix
		pos:  pos
		data: ast.ExprData{
			prefix: ast.PrefixData{operator: token.make(.not, '!', pos), right: inner}
		}
	})
}

fn ast_member(code_ast &ast.Ast, left ast.ExprId, ident string, scope_id string, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.Expr{
		kind: .member
		pos:  pos
		data: ast.ExprData{
			ident: ast.IdentData{left: left, value: ident, scope_id: scope_id, dyn_ident: ast.c_nothing}
		}
	})
}

// ast_scoped_ident builds an expression referencing `ident` defined at `target_scope` from `usage_scope_id`.
fn ast_scoped_ident(code_ast &ast.Ast, ident string, target_scope string, usage_scope_id string, pos w.Pos) ast.ExprId {
	tl := int(target_scope.len)
	is_reachable := target_scope == w.c_global_ident || usage_scope_id == target_scope || (int(usage_scope_id.len) > tl && usage_scope_id.starts_with(target_scope) && usage_scope_id.at(tl) == `.`)
	if is_reachable {
		return ast_ident(code_ast, ident, usage_scope_id, pos)
	}
	gl := int(w.c_global_ident.len)
	rest := if tl > gl && target_scope.starts_with(w.c_global_ident) && target_scope.at(gl) == `.` {
		w.str_view(target_scope, gl + 1, tl)
	} else {
		target_scope
	}
	parts := rest.split('.', code_ast.allocator)

	current := ast_ident(code_ast, parts[0], w.c_global_ident, pos)
	for j := 1; j < parts.len; j++ {
		current = ast_member(code_ast, current, parts[j], usage_scope_id, pos)
	}
	return ast_member(code_ast, current, ident, usage_scope_id, pos)
}

fn ast_index(code_ast &ast.Ast, left ast.ExprId, index ast.ExprId, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.Expr{
		kind: .index
		pos:  pos
		data: ast.ExprData{
			index: ast.IndexData{left: left, right: index}
		}
	})
}

fn ast_call(code_ast &ast.Ast, callee ast.ExprId, args []ast.ExprId, scope_id string, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.Expr{
		kind: .call
		pos:  pos
		data: ast.ExprData{
			call: ast.CallData{left: callee, exprs: args, scope_id: scope_id, or_block: ast.c_nothing}
		}
	})
}

fn ast_fn_call(code_ast &ast.Ast, fn_name string, args []ast.ExprId, scope_id string, pos w.Pos) ast.ExprId {
	callee := ast_ident(code_ast, fn_name, scope_id, pos)
	return ast_call(code_ast, callee, args, scope_id, pos)
}

fn ast_method_call(code_ast &ast.Ast, receiver_name string, method_name string, args []ast.ExprId, scope_id string, pos w.Pos) ast.ExprId {
	receiver := ast_ident(code_ast, receiver_name, scope_id, pos)
	member := ast_member(code_ast, receiver, method_name, scope_id, pos)
	// Receiver first in args - matches method param order (params[0] = receiver)
	all_args := []ast.ExprId{cap: args.len + 1, @allocator: code_ast.allocator}
	all_args << receiver
	for _, a in args {
		all_args << a
	}
	return code_ast.make_expr(ast.Expr{
		kind: .call
		pos:  pos
		data: ast.ExprData{
			call: ast.CallData{
				left:                 member
				exprs:                all_args
				scope_id:             scope_id
				or_block:             ast.c_nothing
				is_receiver_injected: true
			}
		}
	})
}

fn ast_assign(code_ast &ast.Ast, left ast.ExprId, right ast.ExprId, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.Expr{
		kind: .assign
		pos:  pos
		data: ast.ExprData{
			infix: ast.InfixData{left: left, operator: token.make(.assign, '=', pos), right: right}
		}
	})
}

fn ast_infix(code_ast &ast.Ast, left ast.ExprId, operator token.Token, right ast.ExprId, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.Expr{
		kind: .infix
		pos:  pos
		data: ast.ExprData{
			infix: ast.InfixData{left: left, operator: operator, right: right}
		}
	})
}

// Statements

// ast_increment builds `ident = ident + 1`.
fn ast_increment(code_ast &ast.Ast, ident string, scope_id string, pos w.Pos) ast.StmtId {
	return ast_assign_ident_op_one(code_ast, ident, token.make(.plus, '+', pos), scope_id, pos)
}

// ast_decrement builds `ident = ident - 1`.
fn ast_decrement(code_ast &ast.Ast, ident string, scope_id string, pos w.Pos) ast.StmtId {
	return ast_assign_ident_op_one(code_ast, ident, token.make(.dash, '-', pos), scope_id, pos)
}

// ast_assign_ident_op_one builds `ident = ident <operator> 1`.
fn ast_assign_ident_op_one(code_ast &ast.Ast, ident string, operator token.Token, scope_id string, pos w.Pos) ast.StmtId {
	step := ast_infix(code_ast, ast_ident(code_ast, ident, scope_id, pos), operator, ast_literal(code_ast, .integer, '1', pos), pos)
	left := ast_ident(code_ast, ident, scope_id, pos)
	return ast_expr_stmt(code_ast, ast_assign(code_ast, left, step, pos), pos)
}

fn ast_decl(code_ast &ast.Ast, ident string, value ast.ExprId, scope_id string, pos w.Pos) ast.StmtId {
	return code_ast.make_stmt(ast.Stmt{
		kind: .decl
		pos:  pos
		data: ast.StmtData{
			decl: ast.DeclData{ident: ident, scope_id: scope_id, value: value}
		}
	})
}

fn ast_decl_typed(code_ast &ast.Ast, ident string, value ast.ExprId, type_hint_tid types.TypeId, scope_id string, pos w.Pos) ast.StmtId {
	return code_ast.make_stmt(ast.Stmt{
		kind: .decl
		pos:  pos
		data: ast.StmtData{
			decl: ast.DeclData{ident: ident, scope_id: scope_id, value: value, type_hint_tid: type_hint_tid}
		}
	})
}

fn ast_expr_stmt(code_ast &ast.Ast, expr ast.ExprId, pos w.Pos) ast.StmtId {
	return code_ast.make_stmt(ast.Stmt{
		kind: .expr_stmt
		pos:  pos
		data: ast.StmtData{
			es: ast.ExprStmtData{expr: expr}
		}
	})
}
