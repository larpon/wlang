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

fn ast_ident(mut a ast.AST, name string, scope_id string, pos w.Pos) ast.ExprId {
	return a.make_expr(ast.IdentExpr{
		value:    name
		scope_id: scope_id
		pos:      pos
	})
}

fn ast_literal(mut a ast.AST, kind ast.BasicLitKind, value string, pos w.Pos) ast.ExprId {
	return a.make_expr(ast.BasicLitExpr{ pos: pos, kind: kind, value: value })
}

fn ast_addr_of(mut a ast.AST, inner ast.ExprId, pos w.Pos) ast.ExprId {
	return a.make_expr(ast.PrefixExpr{
		pos:      pos
		operator: token.make(.amp, '&', pos)
		right:    inner
	})
}

fn ast_deref(mut a ast.AST, ident_name string, scope_id string, pos w.Pos) ast.ExprId {
	inner := ast_ident(mut a, ident_name, scope_id, pos)
	return ast_addr_of(mut a, ast_addr_of(mut a, inner, pos), pos)
}

fn ast_cast(mut a ast.AST, type types.Type, inner ast.ExprId, pos w.Pos) ast.ExprId {
	return a.make_expr(ast.CastExpr{ pos: pos, type: type, expr: inner })
}

// ast_value_deref builds `*inner` (value dereference of a pointer expression).
fn ast_value_deref(mut a ast.AST, inner ast.ExprId, pos w.Pos) ast.ExprId {
	return a.make_expr(ast.PrefixExpr{
		pos:      pos
		operator: token.make(.star, '*', pos)
		right:    inner
	})
}

// ast_not builds `!inner` (boolean negation).
fn ast_not(mut a ast.AST, inner ast.ExprId, pos w.Pos) ast.ExprId {
	return a.make_expr(ast.PrefixExpr{
		pos:      pos
		operator: token.make(.not, '!', pos)
		right:    inner
	})
}

fn ast_member(mut a ast.AST, left ast.ExprId, ident string, scope_id string, pos w.Pos) ast.ExprId {
	return a.make_expr(ast.MemberExpr{
		pos:      pos
		left:     left
		ident:    ident
		scope_id: scope_id
	})
}

// ast_scoped_ident builds an expression referencing `ident` defined at `target_scope` from `usage_scope_id`.
fn ast_scoped_ident(mut a ast.AST, ident string, target_scope string, usage_scope_id string, pos w.Pos) ast.ExprId {
	is_reachable := target_scope == w.c_global_ident || usage_scope_id == target_scope
		|| usage_scope_id.starts_with(target_scope + '.')
	if is_reachable {
		return ast_ident(mut a, ident, usage_scope_id, pos)
	}
	parts := target_scope.trim_string_left('${w.c_global_ident}.').split('.')
	mut current := ast_ident(mut a, parts[0], usage_scope_id, pos)
	for j := 1; j < parts.len; j++ {
		current = ast_member(mut a, current, parts[j], usage_scope_id, pos)
	}
	return ast_member(mut a, current, ident, usage_scope_id, pos)
}

fn ast_index(mut a ast.AST, left ast.ExprId, index ast.ExprId, pos w.Pos) ast.ExprId {
	return a.make_expr(ast.IndexExpr{
		pos:   pos
		left:  left
		index: index
	})
}

fn ast_call(mut a ast.AST, callee ast.ExprId, args []ast.ExprId, scope_id string, pos w.Pos) ast.ExprId {
	return a.make_expr(ast.CallExpr{
		pos:      pos
		callee:   callee
		args:     args
		scope_id: scope_id
	})
}

fn ast_fn_call(mut a ast.AST, fn_name string, args []ast.ExprId, scope_id string, pos w.Pos) ast.ExprId {
	callee := ast_ident(mut a, fn_name, scope_id, pos)
	return ast_call(mut a, callee, args, scope_id, pos)
}

fn ast_method_call(mut a ast.AST, receiver_name string, method_name string, args []ast.ExprId, scope_id string, pos w.Pos) ast.ExprId {
	receiver := ast_ident(mut a, receiver_name, scope_id, pos)
	member := ast_member(mut a, receiver, method_name, scope_id, pos)
	// Receiver first in args - matches method param order (params[0] = receiver)
	mut all_args := [receiver]
	all_args << args
	return ast_call(mut a, member, all_args, scope_id, pos)
}

fn ast_assign(mut a ast.AST, left ast.ExprId, right ast.ExprId, pos w.Pos) ast.ExprId {
	return a.make_expr(ast.AssignExpr{
		pos:      pos
		left:     left
		operator: token.make(.assign, '=', pos)
		right:    right
	})
}

// Statements

fn ast_decl(mut a ast.AST, ident string, value ast.ExprId, scope_id string, pos w.Pos) ast.StmtId {
	return a.make_stmt(ast.DeclStmt{
		pos:      pos
		ident:    ident
		scope_id: scope_id
		value:    value
	})
}

fn ast_expr_stmt(mut a ast.AST, expr ast.ExprId, pos w.Pos) ast.StmtId {
	return a.make_stmt(ast.ExprStmt{
		pos:  pos
		expr: expr
	})
}
