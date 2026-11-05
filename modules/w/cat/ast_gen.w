// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w
$import w.ast
$import w.facts
$import w.token
$import w.types

// make_expr adds `e` of type `tid` to AST of current unit and returns its id.
fn (c &Cat) make_expr(e ast.Expr, tid types.TypeId) ast.ExprId {
	unit := c.fn_ctx.unit
	id := unit.code_ast.make_expr(e)
	unit.types.set(id, tid)
	return id
}

// make_stmt adds `st` to AST of current unit and returns its id.
@[inline]
fn (c &Cat) make_stmt(st ast.Stmt) ast.StmtId {
	return c.fn_ctx.unit.code_ast.make_stmt(st)
}

@[inline]
fn op_token(kind token.Kind, lexeme string, pos w.Pos) token.Token {
	return token.Token{
		kind:   kind
		lexeme: lexeme
		pos:    pos
	}
}

@[inline]
fn amp_token(pos w.Pos) token.Token {
	return op_token(.amp, '&', pos)
}

@[inline]
fn star_token(pos w.Pos) token.Token {
	return op_token(.star, '*', pos)
}

// make_ident makes identifier `name` used in `scope_id`.
// NOTE: identifiers put in AST are interned, AST outlives memory of CAT.
fn (c &Cat) make_ident(name string, scope_id string, tid types.TypeId, pos w.Pos) ast.ExprId {
	return c.make_expr(ast.Expr{
		kind: .ident
		pos:  pos
		data: ast.ExprData{
			ident: ast.IdentData{
				value:    c.facts.intern_copy(name)
				scope_id: c.facts.intern_copy(scope_id)
			}
		}
	}, tid)
}

// make_member makes `left.name`.
fn (c &Cat) make_member(left ast.ExprId, name string, scope_id string, tid types.TypeId, pos w.Pos) ast.ExprId {
	return c.make_expr(ast.Expr{
		kind: .member
		pos:  pos
		data: ast.ExprData{
			ident: ast.IdentData{
				value:    c.facts.intern_copy(name)
				scope_id: c.facts.intern_copy(scope_id)
				left:     left
			}
		}
	}, tid)
}

// make_int makes integer literal `value` of type `prim`.
fn (c &Cat) make_int(value i64, prim types.Prim, pos w.Pos) ast.ExprId {
	return c.make_expr(ast.Expr{
		kind: .basic_lit
		pos:  pos
		data: ast.ExprData{
			lit: ast.BasicLitData{
				lit_kind: .integer
				value:    '${value}'@(c.fn_ctx.unit.code_ast.allocator)
				lit_type: prim
			}
		}
	}, c.ts.add_primitive(prim))
}

// make_bool makes `true` or `false`.
fn (c &Cat) make_bool(value bool, pos w.Pos) ast.ExprId {
	return c.make_expr(ast.Expr{
		kind: .basic_lit
		pos:  pos
		data: ast.ExprData{
			lit: ast.BasicLitData{
				lit_kind: .bool
				value:    if value { 'true' } else { 'false' }
				lit_type: .bool
			}
		}
	}, c.ts.add_primitive(.bool))
}

// make_string makes string literal `value`.
fn (c &Cat) make_string(value string, pos w.Pos) ast.ExprId {
	cloned := value.clone(c.fn_ctx.unit.code_ast.allocator)
	return c.make_expr(ast.Expr{
		kind: .basic_lit
		pos:  pos
		data: ast.ExprData{
			lit: ast.BasicLitData{
				lit_kind: .string
				value:    cloned
				raw:      escape_raw(cloned, c.fn_ctx.unit.code_ast.allocator)
			}
		}
	}, c.ts.tid_string())
}

// escape_raw returns `value` escaped for a string literal between `'`.
fn escape_raw(value string, allocator mem.Allocator) string {
	has_escapes := false
	for i := u32(0); i < value.len; i++ {
		char_code := value[i]
		if char_code == `\\` || char_code == `'` || char_code == `\n` || char_code == `\t` || char_code == `\r`
			|| char_code == `$` || char_code < 32 {
			has_escapes = true
			break
		}
	}
	if !has_escapes {
		return value
	}
	buf := []u8{cap: int(value.len) + 8, @allocator: allocator}
	hex :: '0123456789abcdef'
	for i := u32(0); i < value.len; i++ {
		char_code :: value[i]
		match char_code {
			`\\` {
				buf << `\\`
				buf << `\\`
			}
			`'` {
				buf << `\\`
				buf << `'`
			}
			`\n` {
				buf << `\\`
				buf << `n`
			}
			`\t` {
				buf << `\\`
				buf << `t`
			}
			`\r` {
				buf << `\\`
				buf << `r`
			}
			`$` {
				buf << `\\`
				buf << `$`
			}
			else {
				if char_code < 32 {
					buf << `\\`
					buf << `x`
					buf << hex[char_code >> 4]
					buf << hex[char_code & 15]
				} else {
					buf << char_code
				}
			}
		}
	}
	return string{
		str: buf.data
		len: u32(buf.len)
	}
}

// make_call makes call `callee(args)` of type `tid`.
fn (c &Cat) make_call(callee ast.ExprId, args []ast.ExprId, tid types.TypeId, pos w.Pos) ast.ExprId {
	return c.make_expr(ast.Expr{
		kind: .call
		pos:  pos
		data: ast.ExprData{
			call: ast.CallData{
				left:     callee
				exprs:    args
				scope_id: c.cur_scope()
			}
		}
	}, tid)
}

// make_prefix makes prefix expression `<lexeme>right` of type `tid`.
fn (c &Cat) make_prefix(kind token.Kind, lexeme string, right ast.ExprId, tid types.TypeId, pos w.Pos) ast.ExprId {
	if kind == .amp {
		c.note_addr_taken(right)
	}
	return c.make_expr(ast.Expr{
		kind: .prefix
		pos:  pos
		data: ast.ExprData{prefix: ast.PrefixData{operator: op_token(kind, lexeme, pos), right: right}}
	}, tid)
}

// note_addr_taken adds root variable `x` of `x`, `x.f` or `x[i]` in `id` to `facts.addr_taken`.
fn (c &Cat) note_addr_taken(id ast.ExprId) {
	a := c.fn_ctx.unit.code_ast
	cur_id := id
	for {
		expr :: a.expr(cur_id)
		if expr.kind == .member {
			cur_id = expr.data.ident.left
		} else if expr.kind == .index {
			cur_id = expr.data.index.left
		} else {
			if expr.kind == .ident {
				c.facts.addr_taken[expr.data.ident.value] = true
			}
			return
		}
	}
}

// make_infix makes infix expression `left <lexeme> right` of type `tid`.
fn (c &Cat) make_infix(kind token.Kind, lexeme string, left ast.ExprId, right ast.ExprId, tid types.TypeId, pos w.Pos) ast.ExprId {
	return c.make_expr(ast.Expr{
		kind: .infix
		pos:  pos
		data: ast.ExprData{infix: ast.InfixData{left: left, operator: op_token(kind, lexeme, pos), right: right}}
	}, tid)
}

// make_assign_stmt makes expression statement `left = right`.
fn (c &Cat) make_assign_stmt(left ast.ExprId, right ast.ExprId, pos w.Pos) ast.StmtId {
	assign_id := c.make_expr(ast.Expr{
		kind: .assign
		pos:  pos
		data: ast.ExprData{infix: ast.InfixData{left: left, operator: op_token(.assign, '=', pos), right: right}}
	}, 0)
	return c.make_expr_stmt(assign_id, pos)
}

// make_cast makes cast of `value` to `tid`.
fn (c &Cat) make_cast(value ast.ExprId, tid types.TypeId, pos w.Pos) ast.ExprId {
	return c.make_expr(ast.Expr{
		kind: .cast_expr
		pos:  pos
		data: ast.ExprData{group: ast.GroupData{left: value, tid: tid, is_generated: true}}
	}, tid)
}

// make_expr_stmt makes expression statement of `id`.
fn (c &Cat) make_expr_stmt(id ast.ExprId, pos w.Pos) ast.StmtId {
	return c.make_stmt(ast.Stmt{
		kind: .expr_stmt
		pos:  pos
		data: ast.StmtData{es: ast.ExprStmtData{expr: id}}
	})
}

// make_decl makes declaration `name := value` in `scope_id` and registers variable `name`.
fn (c &Cat) make_decl(name string, value ast.ExprId, tid types.TypeId, scope_id string, pos w.Pos) ast.StmtId {
	interned_name := c.facts.intern_copy(name)
	if !c.facts.insert_owned(scope_id, facts.ObjectRec{kind: .var_obj, ident: interned_name, tid: tid}) {
		// a variable the check already declared, like a `for .. in` value, is declared again with its type
		ref :: c.facts.find_in_scope(interned_name, scope_id)
		existing :: c.facts.object_at(ref.si, ref.oi)
		if existing.kind != .var_obj || !c.is_same_type(existing.tid, tid) {
			type_name :: c.type_source_name(tid)
			panic('(${@code.file}:${@code.line}) `${name}` of type `${type_name}` is already declared in `${scope_id}`')
		}
	}
	return c.make_stmt(ast.Stmt{
		kind: .decl
		pos:  pos
		data: ast.StmtData{
			decl: ast.DeclData{
				ident:         interned_name
				scope_id:      c.facts.intern_copy(scope_id)
				value:         value
				type_hint_tid: tid
			}
		}
	})
}

// make_block makes block of `body`, with own scope if `is_scoped`.
fn (c &Cat) make_block(body []ast.StmtId, scope_id string, is_scoped bool, pos w.Pos) ast.StmtId {
	return c.make_stmt(ast.Stmt{
		kind: .block
		pos:  pos
		data: ast.StmtData{
			block: ast.BlockData{
				body:      body
				is_scoped: is_scoped
				scope_id:  c.facts.intern_copy(scope_id)
			}
		}
	})
}

// make_if_stmt makes statement `if cond { body }` with optional else branch `else_id`.
fn (c &Cat) make_if_stmt(cond ast.ExprId, body ast.StmtId, else_id ast.StmtId, pos w.Pos) ast.StmtId {
	if_id := c.make_expr(ast.Expr{
		kind: .if_expr
		pos:  pos
		data: ast.ExprData{
			if: ast.IfExprData{
				cond:    cond
				body:    body
				else_id: else_id
			}
		}
	}, 0)
	return c.make_expr_stmt(if_id, pos)
}

// cur_scope returns scope id of code being checked or rewritten.
@[inline]
fn (c &Cat) cur_scope() string {
	if c.fn_ctx.scope_id != '' {
		return c.fn_ctx.scope_id
	}
	return c.fn_ctx.unit.scope_id
}

// tmp_name returns a new temporary variable name `__<prefix><n>`.
fn (c &Cat) tmp_name(prefix string) string {
	c.tmp_count++
	return c.facts.intern('__${prefix}${c.tmp_count}'@(c.facts.allocator))
}
