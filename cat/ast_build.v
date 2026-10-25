// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// AST builder helpers for CAT desugaring.
// TODO: make them methods on AST and find a way to generate AST nodes *from strings*
module cat

import w
import w.ast
import w.token
import w.types

// Expressions

fn ast_ident(mut code_ast ast.AST, name string, scope_id string, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.IdentExpr{
		value:    name
		scope_id: scope_id
		pos:      pos
	})
}

fn ast_literal(mut code_ast ast.AST, kind ast.BasicLitKind, value string, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.BasicLitExpr{ pos: pos, kind: kind, value: value })
}

fn ast_addr_of(mut code_ast ast.AST, inner ast.ExprId, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.PrefixExpr{
		pos:      pos
		operator: token.make(.amp, '&', pos)
		right:    inner
	})
}

fn ast_deref(mut code_ast ast.AST, ident_name string, scope_id string, pos w.Pos) ast.ExprId {
	return ast_value_deref(mut code_ast, ast_ident(mut code_ast, ident_name, scope_id,
		pos), pos)
}

fn ast_cast(mut code_ast ast.AST, type types.Type, inner ast.ExprId, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.CastExpr{
		pos:          pos
		type:         type
		expr:         inner
		is_generated: true
	})
}

// ast_value_deref builds `*inner` (value dereference of a pointer expression).
fn ast_value_deref(mut code_ast ast.AST, inner ast.ExprId, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.PrefixExpr{
		pos:      pos
		operator: token.make(.star, '*', pos)
		right:    inner
	})
}

// ast_not builds `!inner` (boolean negation).
fn ast_not(mut code_ast ast.AST, inner ast.ExprId, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.PrefixExpr{
		pos:      pos
		operator: token.make(.not, '!', pos)
		right:    inner
	})
}

fn ast_member(mut code_ast ast.AST, left ast.ExprId, ident string, scope_id string, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.MemberExpr{
		pos:      pos
		left:     left
		ident:    ident
		scope_id: scope_id
	})
}

// ast_scoped_ident builds an expression referencing `ident` defined at `target_scope` from `usage_scope_id`.
fn ast_scoped_ident(mut code_ast ast.AST, ident string, target_scope string, usage_scope_id string, pos w.Pos) ast.ExprId {
	is_reachable := target_scope == w.c_global_ident || usage_scope_id == target_scope
		|| usage_scope_id.starts_with(target_scope + '.')
	if is_reachable {
		return ast_ident(mut code_ast, ident, usage_scope_id, pos)
	}
	parts := target_scope.trim_string_left('${w.c_global_ident}.').split('.')

	mut current := ast_ident(mut code_ast, parts[0], w.c_global_ident, pos)
	for j := 1; j < parts.len; j++ {
		current = ast_member(mut code_ast, current, parts[j], usage_scope_id, pos)
	}
	return ast_member(mut code_ast, current, ident, usage_scope_id, pos)
}

fn ast_index(mut code_ast ast.AST, left ast.ExprId, index ast.ExprId, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.IndexExpr{
		pos:   pos
		left:  left
		index: index
	})
}

fn ast_call(mut code_ast ast.AST, callee ast.ExprId, args []ast.ExprId, scope_id string, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.CallExpr{
		pos:      pos
		callee:   callee
		args:     args
		scope_id: scope_id
	})
}

fn ast_fn_call(mut code_ast ast.AST, fn_name string, args []ast.ExprId, scope_id string, pos w.Pos) ast.ExprId {
	callee := ast_ident(mut code_ast, fn_name, scope_id, pos)
	return ast_call(mut code_ast, callee, args, scope_id, pos)
}

fn ast_method_call(mut code_ast ast.AST, receiver_name string, method_name string, args []ast.ExprId, scope_id string, pos w.Pos) ast.ExprId {
	receiver := ast_ident(mut code_ast, receiver_name, scope_id, pos)
	member := ast_member(mut code_ast, receiver, method_name, scope_id, pos)
	// Receiver first in args - matches method param order (params[0] = receiver)
	mut all_args := [receiver]
	all_args << args
	return code_ast.make_expr(ast.CallExpr{
		pos:                  pos
		callee:               member
		args:                 all_args
		scope_id:             scope_id
		is_receiver_injected: true
	})
}

fn ast_assign(mut code_ast ast.AST, left ast.ExprId, right ast.ExprId, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.AssignExpr{
		pos:      pos
		left:     left
		operator: token.make(.assign, '=', pos)
		right:    right
	})
}

fn ast_infix(mut code_ast ast.AST, left ast.ExprId, operator token.Token, right ast.ExprId, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.InfixExpr{
		pos:      pos
		left:     left
		operator: operator
		right:    right
	})
}

// Statements

// ast_increment builds `ident = ident + 1`.
fn ast_increment(mut code_ast ast.AST, ident string, scope_id string, pos w.Pos) ast.StmtId {
	return ast_assign_ident_op_one(mut code_ast, ident, token.make(.plus, '+', pos), scope_id,
		pos)
}

// ast_decrement builds `ident = ident - 1`.
fn ast_decrement(mut code_ast ast.AST, ident string, scope_id string, pos w.Pos) ast.StmtId {
	return ast_assign_ident_op_one(mut code_ast, ident, token.make(.dash, '-', pos), scope_id,
		pos)
}

// ast_assign_ident_op_one builds `ident = ident <operator> 1`.
fn ast_assign_ident_op_one(mut code_ast ast.AST, ident string, operator token.Token, scope_id string, pos w.Pos) ast.StmtId {
	step := ast_infix(mut code_ast, ast_ident(mut code_ast, ident, scope_id, pos), operator,
		ast_literal(mut code_ast, .integer, '1', pos), pos)
	left := ast_ident(mut code_ast, ident, scope_id, pos)
	return ast_expr_stmt(mut code_ast, ast_assign(mut code_ast, left, step, pos), pos)
}

fn ast_decl(mut code_ast ast.AST, ident string, value ast.ExprId, scope_id string, pos w.Pos) ast.StmtId {
	return code_ast.make_stmt(ast.DeclStmt{
		pos:      pos
		ident:    ident
		scope_id: scope_id
		value:    value
	})
}

fn ast_decl_typed(mut code_ast ast.AST, ident string, value ast.ExprId, type_hint types.Type, scope_id string, pos w.Pos) ast.StmtId {
	return code_ast.make_stmt(ast.DeclStmt{
		pos:       pos
		ident:     ident
		scope_id:  scope_id
		value:     value
		type_hint: type_hint
	})
}

fn ast_expr_stmt(mut code_ast ast.AST, expr ast.ExprId, pos w.Pos) ast.StmtId {
	return code_ast.make_stmt(ast.ExprStmt{
		pos:  pos
		expr: expr
	})
}
