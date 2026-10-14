// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.token
$import w.types

// ChanOrSuffix is the optional `or { ... }`, `!` or `?` after a channel transaction.
struct ChanOrSuffix {
	or_block  ast.StmtId
	propagate bool
}

// chan_mark_used marks `chan`, `<-` or `select` as used, which then implicitly `$import`s `async`.
fn (p &Parser) chan_mark_used() {
	p.facts.code.has_chan = true
	p.dotted_idents[w.c_sync_module] = true
}

// chan_type parses `chan <type>`.
fn (p &Parser) chan_type() types.TypeId {
	p.next() // consume `chan`
	p.chan_mark_used()
	poly_args := []types.TypeId{cap: 1, @allocator: p.types_reg.allocator}
	poly_args << p.type()
	return p.types_reg.add(types.TypeRec{
		kind: .deferred
		data: types.TypeData{
			named: types.NamedData{
				scope_id:  w.c_sync_scope_id
				ident:     w.c_sync_chan_ident
				poly_args: poly_args
			}
		}
	})
}

// chan_ident returns an `.ident` expression of `ident` in the current scope.
fn (p &Parser) chan_ident(ident string, pos w.Pos) ast.ExprId {
	return p.code_ast.make_expr(ast.Expr{
		kind: .ident
		pos:  pos
		data: ast.ExprData{
			ident: ast.IdentData{
				value:    ident
				scope_id: p.facts.cur_scope_id()
			}
		}
	})
}

// chan_member returns `<left>.<ident>`.
fn (p &Parser) chan_member(left ast.ExprId, ident string, pos w.Pos) ast.ExprId {
	return p.code_ast.make_expr(ast.Expr{
		kind: .member
		pos:  pos
		data: ast.ExprData{
			ident: ast.IdentData{
				value:    ident
				scope_id: p.facts.cur_scope_id()
				left:     left
			}
		}
	})
}

// chan_call returns `<left>.<method>(<args>)` with an optional `or { ... }` / propagation.
fn (p &Parser) chan_call(left ast.ExprId, method string, args []ast.ExprId, suffix ChanOrSuffix, pos w.Pos) ast.ExprId {
	return p.code_ast.make_expr(ast.Expr{
		kind: .call
		pos:  pos
		data: ast.ExprData{
			call: ast.CallData{
				left:      p.chan_member(left, method, pos)
				exprs:     args
				scope_id:  p.facts.cur_scope_id()
				or_block:  suffix.or_block
				propagate: suffix.propagate
			}
		}
	})
}

// chan_args returns `args` as a parser allocated array.
fn (p &Parser) chan_args(args ...ast.ExprId) []ast.ExprId {
	out := []ast.ExprId{cap: args.len, @allocator: p.code_ast.allocator}
	for _, a in args {
		out << a
	}
	return out
}

// chan_decl returns `<ident> := <value>`.
fn (p &Parser) chan_decl(ident string, value ast.ExprId, scope_id string, pos w.Pos) ast.StmtId {
	return p.code_ast.make_stmt(ast.Stmt{
		kind: .decl
		pos:  pos
		data: ast.StmtData{
			decl: ast.DeclData{
				ident:    ident
				scope_id: scope_id
				value:    value
				hints:    w.Hints.zero
			}
		}
	})
}

// chan_expr_stmt returns `expr` as a statement.
fn (p &Parser) chan_expr_stmt(expr ast.ExprId, pos w.Pos) ast.StmtId {
	return p.code_ast.make_stmt(ast.Stmt{
		kind: .expr_stmt
		pos:  pos
		data: ast.StmtData{
			es: ast.ExprStmtData{expr: expr}
		}
	})
}

// chan_int returns an integer literal (`-1`, `0`, ...).
fn (p &Parser) chan_int(value string, pos w.Pos) ast.ExprId {
	return p.code_ast.make_expr(ast.Expr{
		kind: .basic_lit
		pos:  pos
		data: ast.ExprData{
			lit: ast.BasicLitData{lit_kind: .integer, value: value}
		}
	})
}

// chan_cast returns `<tid>(<expr>)` (a generated cast).
fn (p &Parser) chan_cast(tid types.TypeId, expr ast.ExprId, pos w.Pos) ast.ExprId {
	return p.code_ast.make_expr(ast.Expr{
		kind: .cast_expr
		pos:  pos
		data: ast.ExprData{
			group: ast.GroupData{
				left:         expr
				tid:          tid
				is_generated: true
			}
		}
	})
}

// chan_or_suffix parses an optional `or { ... }`, `!` or `?` after a channel transaction.
fn (p &Parser) chan_or_suffix(or_block ast.StmtId) ChanOrSuffix {
	if or_block != ast.c_nothing {
		return ChanOrSuffix{
			or_block: or_block
		}
	}
	if p.cur().kind == .key_or {
		p.next() // consume `or`
		return ChanOrSuffix{
			or_block: p.block_stmt()
		}
	}
	if p.cur().kind in [2]token.Kind{.not, .question} && p.cur().pos.line == p.prev().pos.line {
		p.next() // consume `!` / `?`
		return ChanOrSuffix{
			propagate: true
		}
	}
	return ChanOrSuffix{}
}

// chan_init_expr (Prefix/NUD) parses `chan <type>{}` and `chan <type>{cap: <expr>}`.
pub fn chan_init_expr(p &Parser) ast.ExprId {
	start_pos := p.cur().pos
	p.next() // consume `chan`
	p.chan_mark_used()
	elem_tid := p.type()
	p.expect(.lcbr) or {
		return p.error_expr('(${@code.file}:${@code.line}) expected `{` in channel init `chan <type>{}`: ${err.msg()}'@error,
			pos: start_pos.extend(p.cur().pos)
		)
	}
	cap := ast.c_nothing
	for !p.check(.rcbr) && !p.done() {
		if p.cur().kind != .ident || p.peek(1).kind != .colon {
			return p.error_expr('(${@code.file}:${@code.line}) channel initializer expects a `${w.c_chan_cap_field}: <expr>` entry'@error,
				pos: start_pos.extend(p.cur().pos)
			)
		}
		key_tok := p.cur()
		p.next() // ident
		p.next() // colon
		value := p.expr(.lowest)
		if key_tok.lexeme != w.c_chan_cap_field {
			return p.error_expr('(${@code.file}:${@code.line}) channel initializer does not accept `${key_tok.lexeme}:` key, use `${w.c_chan_cap_field}`'@error,
				pos: key_tok.pos
			)
		}
		cap = value
		if p.match(.comma) {
			continue
		}
		break
	}
	p.expect(.rcbr) or {
		return p.error_expr('(${@code.file}:${@code.line}) expected `}` at end of channel init: ${err.msg()}'@error,
			pos: start_pos.extend(p.cur().pos)
		)
	}
	if p.mode == .fmt {
		return p.code_ast.make_expr(ast.Expr{
			kind: .chan_expr
			pos:  start_pos
			data: ast.ExprData{
				chan_: ast.ChanData{
					chan_kind: ast.ChanExprKind.init
					elem_tid:  elem_tid
					cap_id:    cap
				}
			}
		})
	}
	// `sync.__new_chan.<T>(u32(<cap>))`
	n := p.chan_cast(p.types_reg.add_primitive(.u32), if cap == ast.c_nothing {
		p.chan_int('0', start_pos)
	} else {
		cap
	}, start_pos)
	poly_args := []types.TypeId{cap: 1, @allocator: p.code_ast.allocator}
	poly_args << elem_tid
	return p.code_ast.make_expr(ast.Expr{
		kind: .call
		pos:  start_pos
		data: ast.ExprData{
			call: ast.CallData{
				left:      p.chan_member(p.chan_ident(w.c_sync_module, start_pos), w.c_sync_new_chan_fn, start_pos)
				exprs:     p.chan_args(n)
				scope_id:  p.facts.cur_scope_id()
				poly_args: poly_args
			}
		}
	})
}

// arrow_prefix_expr (Prefix/NUD) parses `<-<channel>` (pop) with optional `or { ... }`, `!` or `?`.
pub fn arrow_prefix_expr(p &Parser) ast.ExprId {
	start_pos := p.cur().pos
	p.next() // consume `<-`
	p.chan_mark_used()
	ch := p.expr(.prefix)
	stolen_or := ast.c_nothing
	// `<-chs[0] or { ... }` the `or` belongs to the pop, not the index
	ch_expr := p.code_ast.expr(ch)
	if ch_expr.kind == .index && ch_expr.data.index.or_block != ast.c_nothing {
		stolen_or = ch_expr.data.index.or_block
		ch_expr.data.index.or_block = ast.c_nothing
		p.code_ast.set_expr(ch, ch_expr)
		p.facts.stats.desugar.index_or_expr--
	}
	suffix := p.chan_or_suffix(stolen_or)
	if p.mode == .fmt || p.state.in_select_head {
		return p.code_ast.make_expr(ast.Expr{
			kind: .chan_expr
			pos:  start_pos
			data: ast.ExprData{
				chan_: ast.ChanData{
					chan_kind: ast.ChanExprKind.pop
					right:     ch
					or_block:  suffix.or_block
					propagate: suffix.propagate
				}
			}
		})
	}
	method := if suffix.or_block != ast.c_nothing || suffix.propagate {
		w.c_chan_option_popval_method
	} else {
		w.c_chan_popval_method
	}
	return p.chan_call(ch, method, []ast.ExprId{@allocator: p.code_ast.allocator}, suffix, start_pos)
}

// arrow_infix_expr (Infix/LED) parses `<channel> <- <expr>` (push) with optional `or { ... }`, `!` or `?`.
pub fn arrow_infix_expr(p &Parser, left ast.ExprId) ast.ExprId {
	tok := p.cur()
	p.next() // consume `<-`
	p.chan_mark_used()
	right := p.expr(tok.precedence())
	suffix := p.chan_or_suffix(ast.c_nothing)
	if p.mode == .fmt || p.state.in_select_head {
		return p.code_ast.make_expr(ast.Expr{
			kind: .chan_expr
			pos:  tok.pos
			data: ast.ExprData{
				chan_: ast.ChanData{
					chan_kind: ast.ChanExprKind.push
					left:      left
					right:     right
					or_block:  suffix.or_block
					propagate: suffix.propagate
				}
			}
		})
	}
	method := if suffix.or_block != ast.c_nothing || suffix.propagate {
		w.c_chan_option_pushval_method
	} else {
		w.c_chan_pushval_method
	}
	return p.chan_call(left, method, p.chan_args(right), suffix, tok.pos)
}

// chan_guard_pop turns the `<-ch` of `if x := <-ch {` into the option pop.
fn (p &Parser) chan_guard_pop(cond ast.ExprId) {
	call := p.code_ast.expr(cond)
	if call.kind != .call {
		return
	}
	callee := p.code_ast.expr(call.data.call.left)
	if callee.kind == .member && callee.data.ident.value == w.c_chan_popval_method {
		callee.data.ident.value = w.c_chan_guard_popval_method
		p.code_ast.set_expr(call.data.call.left, callee)
	}
}

// select_expr (Prefix/NUD) parses `select { <branches> }`.
//
// The branches are `x := <-ch {`, `x = <-ch {`, `ch <- x {`, a timeout `<expr> {` or `else {`.
// The `select` is desugared to statements calling `sync.channel_select`, collected in `p.state.prelude`,
// and its value, `false` if all channels are closed.
pub fn select_expr(p &Parser) ast.ExprId {
	start_pos := p.cur().pos
	p.next() // consume `select`
	p.chan_mark_used()
	p.expect(.lcbr) or {
		return p.error_expr('(${@code.file}:${@code.line}) expected `{` after `select`: ${err.msg()}'@error,
			pos: start_pos
		)
	}
	branches := []ast.SelectBranch{@allocator: p.code_ast.allocator}
	has_else := false
	has_timeout := false
	for !p.check(.rcbr) && !p.done() {
		branch_pos := p.cur().pos
		branch := ast.SelectBranch{
			pos: branch_pos
		}
		if p.cur().kind == .key_else {
			if has_timeout {
				p.errors << w.make_error(.parser, 'timeout `> t` and `else` are mutually exclusive `select` keys',
					pos: branch_pos
				)
			}
			if has_else {
				p.errors << w.make_error(.parser, 'at most one `else` branch allowed in `select` block',
					pos: branch_pos
				)
			}
			p.next() // consume `else`
			branch.kind = ast.SelectBranchKind.else
			has_else = true
		} else {
			saved_in_select_head := p.state.in_select_head
			p.state.in_select_head = true
			if p.cur().kind == .ident && p.peek(1).kind == .decl_assign {
				branch.kind = ast.SelectBranchKind.pop_decl
				branch.ident = p.cur().lexeme
				p.next() // consume ident
				p.next() // consume `:=`
				branch.expr = p.expr(.lowest)
			} else {
				expr_id := p.expr(.lowest)
				expr := p.code_ast.expr(expr_id)
				if expr.kind == .assign && expr.data.infix.src_op.kind == .assign {
					branch.kind = ast.SelectBranchKind.pop_assign
					branch.left = expr.data.infix.left
					branch.expr = expr.data.infix.right
				} else if expr.kind == .chan_expr && expr.data.chan_.chan_kind == ast.ChanExprKind.push {
					branch.kind = ast.SelectBranchKind.push
					branch.expr = expr_id
				} else {
					if has_else {
						p.errors << w.make_error(.parser, '`else` and timeout value are mutually exclusive `select` keys',
							pos: branch_pos
						)
					}
					if has_timeout {
						p.errors << w.make_error(.parser, 'at most one timeout branch allowed in `select` block',
							pos: branch_pos
						)
					}
					branch.kind = ast.SelectBranchKind.timeout
					branch.expr = expr_id
					has_timeout = true
				}
			}
			p.state.in_select_head = saved_in_select_head
			if branch.kind == ast.SelectBranchKind.pop_decl || branch.kind == ast.SelectBranchKind.pop_assign {
				pop := p.code_ast.expr(branch.expr)
				if pop.kind != .chan_expr || pop.data.chan_.chan_kind != ast.ChanExprKind.pop {
					p.errors << w.make_error(.parser, 'select key: receive expression expected',
						pos: branch_pos
					)
					branch.kind = ast.SelectBranchKind.timeout
				}
			}
		}
		branch.body = p.block_stmt()
		branches << branch
	}
	p.expect(.rcbr) or {
		return p.error_expr('(${@code.file}:${@code.line}) expected `}` at end of `select`: ${err.msg()}'@error,
			pos: start_pos
		)
	}
	if p.mode == .fmt {
		return p.code_ast.make_expr(ast.Expr{
			kind: .chan_expr
			pos:  start_pos
			data: ast.ExprData{
				chan_: ast.ChanData{
					chan_kind: ast.ChanExprKind.select
					branches:  branches
				}
			}
		})
	}
	return p.desugar_select(start_pos, branches)
}

// desugar_select turns `branches` into `p.state.prelude` statements and returns the value of the `select`.
//
// ```w
// __select_N_ch_0 := <channel>
// __select_N_obj_0 := __select_N_ch_0.__zero_elem() // `.__elem(<value>)` for a push
// __select_N_chs := [__select_N_ch_0.ch, ...]
// __select_N_dirs := [sync.Direction.pop, ...]
// __select_N_objs := [&void(&__select_N_obj_0), ...]
// __select_N_idx := sync.channel_select(__select_N_chs, __select_N_dirs, __select_N_objs, <timeout>)
// // ... `.free()` the arrays
// if __select_N_idx == 0 { x := __select_N_obj_0 ... } else if __select_N_idx == -1 { <timeout/else> }
// ```
// The value is `__select_N_idx != -2`.
fn (p &Parser) desugar_select(pos w.Pos, branches []ast.SelectBranch) ast.ExprId {
	prefix := '${w.c_select_tmp_prefix}${p.state.selects}_'@(p.code_ast.allocator)
	p.state.selects++
	scope_id := p.facts.cur_scope_id()
	no_suffix := ChanOrSuffix{}
	prelude := []ast.StmtId{@allocator: p.code_ast.allocator}
	chans := []ast.ExprId{@allocator: p.code_ast.allocator}
	dirs := []ast.ExprId{@allocator: p.code_ast.allocator}
	objs := []ast.ExprId{@allocator: p.code_ast.allocator}
	obj_idents := []string{cap: branches.len, @allocator: p.allocator}
	timeout := ast.c_nothing
	has_else := false
	for _, branch in branches {
		if branch.kind == ast.SelectBranchKind.else {
			has_else = true
			obj_idents << ''
			continue
		}
		if branch.kind == ast.SelectBranchKind.timeout {
			timeout = branch.expr
			obj_idents << ''
			continue
		}
		ce := p.code_ast.expr(branch.expr).data.chan_
		ch_tmp := '${prefix}ch_${chans.len}'@(p.code_ast.allocator)
		obj_tmp := '${prefix}obj_${chans.len}'@(p.code_ast.allocator)
		is_push := branch.kind == ast.SelectBranchKind.push
		prelude << p.chan_decl(ch_tmp, if is_push { ce.left } else { ce.right }, scope_id, branch.pos)
		obj_value := if is_push {
			p.chan_call(p.chan_ident(ch_tmp, branch.pos), w.c_chan_elem_method, p.chan_args(ce.right), no_suffix, branch.pos)
		} else {
			p.chan_call(p.chan_ident(ch_tmp, branch.pos), w.c_chan_zero_elem_method, []ast.ExprId{@allocator: p.code_ast.allocator}, no_suffix, branch.pos)
		}
		prelude << p.chan_decl(obj_tmp, obj_value, scope_id, branch.pos)
		chans << p.chan_member(p.chan_ident(ch_tmp, branch.pos), w.c_chan_channel_field, branch.pos)
		direction := p.chan_member(p.chan_ident(w.c_sync_module, branch.pos), w.c_sync_direction_ident, branch.pos)
		dirs << p.chan_member(direction, if is_push { 'push' } else { 'pop' }, branch.pos)
		addr := p.code_ast.make_expr(ast.Expr{
			kind: .prefix
			pos:  branch.pos
			data: ast.ExprData{
				prefix: ast.PrefixData{
					operator: token.make(.amp, '&', branch.pos)
					right:    p.chan_ident(obj_tmp, branch.pos)
				}
			}
		})
		objs << p.chan_cast(p.types_reg.with_refs(p.types_reg.tid_void(), 1), addr, branch.pos)
		obj_idents << obj_tmp
	}
	chan_tid := p.types_reg.add_deferred(w.c_sync_scope_id, w.c_sync_channel_ident, 1)
	dir_tid := p.types_reg.add_deferred(w.c_sync_scope_id, w.c_sync_direction_ident, 0)
	chs_tmp := '${prefix}chs'@(p.code_ast.allocator)
	dirs_tmp := '${prefix}dirs'@(p.code_ast.allocator)
	objs_tmp := '${prefix}objs'@(p.code_ast.allocator)
	idx_tmp := '${prefix}idx'@(p.code_ast.allocator)
	prelude << p.chan_decl(chs_tmp, p.chan_array(chans, chan_tid, pos), scope_id, pos)
	prelude << p.chan_decl(dirs_tmp, p.chan_array(dirs, dir_tid, pos), scope_id, pos)
	prelude << p.chan_decl(objs_tmp, p.chan_array(objs, p.types_reg.with_refs(p.types_reg.tid_void(), 1), pos), scope_id, pos)
	timeout_expr := if timeout != ast.c_nothing {
		timeout
	} else if has_else {
		p.chan_int('0', pos)
	} else {
		// `time.infinite`
		p.chan_cast(p.types_reg.add_primitive(.i64), p.chan_int('9223372036854775807', pos), pos)
	}
	select_call := p.code_ast.make_expr(ast.Expr{
		kind: .call
		pos:  pos
		data: ast.ExprData{
			call: ast.CallData{
				left:     p.chan_member(p.chan_ident(w.c_sync_module, pos), w.c_sync_channel_select_fn, pos)
				exprs:    p.chan_args(p.chan_ident(chs_tmp, pos), p.chan_ident(dirs_tmp, pos), p.chan_ident(objs_tmp, pos), timeout_expr)
				scope_id: scope_id
			}
		}
	})
	prelude << p.chan_decl(idx_tmp, select_call, scope_id, pos)
	for _, tmp in [3]string{objs_tmp, dirs_tmp, chs_tmp} {
		prelude << p.chan_expr_stmt(p.chan_call(p.chan_ident(tmp, pos), w.c_array_free_method, []ast.ExprId{@allocator: p.code_ast.allocator}, no_suffix, pos), pos)
	}
	// `if __select_N_idx == <i> { ... } else if ...`
	conds := []ast.ExprId{cap: branches.len, @allocator: p.code_ast.allocator}
	bodies := []ast.StmtId{cap: branches.len, @allocator: p.code_ast.allocator}
	event_idx := 0
	for i, branch in branches {
		value := if branch.kind == ast.SelectBranchKind.else || branch.kind == ast.SelectBranchKind.timeout {
			'-1'
		} else {
			event_idx++
			'${event_idx - 1}'@(p.code_ast.allocator)
		}
		conds << p.code_ast.make_expr(ast.Expr{
			kind: .infix
			pos:  branch.pos
			data: ast.ExprData{
				infix: ast.InfixData{
					left:     p.chan_ident(idx_tmp, branch.pos)
					operator: token.make(.eq, '==', branch.pos)
					right:    p.chan_int(value, branch.pos)
				}
			}
		})
		bodies << p.chan_branch_body(branch, obj_idents[i])
	}
	if branches.len > 0 {
		elseif := []ast.ElseIf{cap: branches.len, @allocator: p.code_ast.allocator}
		for i in 1..branches.len {
			elseif << ast.ElseIf{
				pos:  branches[i].pos
				cond: conds[i]
				body: bodies[i]
			}
		}
		prelude << p.chan_expr_stmt(p.code_ast.make_expr(ast.Expr{
			kind: .if_expr
			pos:  pos
			data: ast.ExprData{
				if_: ast.IfExprData{
					cond:   conds[0]
					body:   bodies[0]
					elseif: elseif
				}
			}
		}), pos)
	}
	for _, sid in prelude {
		p.state.prelude << sid
	}
	value := p.code_ast.make_expr(ast.Expr{
		kind: .infix
		pos:  pos
		data: ast.ExprData{
			infix: ast.InfixData{
				left:     p.chan_ident(idx_tmp, pos)
				operator: token.make(.ne, '!=', pos)
				right:    p.chan_int('-2', pos)
			}
		}
	})
	p.state.select_values[int(value)] = true
	return value
}

// chan_array returns `[<exprs>]` or `[]<elem_tid>{}` if `exprs` is empty.
fn (p &Parser) chan_array(exprs []ast.ExprId, elem_tid types.TypeId, pos w.Pos) ast.ExprId {
	p.facts.stats.desugar.array_init_expr++
	if exprs.len == 0 {
		return p.code_ast.make_expr(ast.Expr{
			kind: .array_init
			pos:  pos
			data: ast.ExprData{
				array_ini: ast.ArrayInitData{
					tid: elem_tid
				}
			}
		})
	}
	return p.code_ast.make_expr(ast.Expr{
		kind: .array_init
		pos:  pos
		data: ast.ExprData{
			array_ini: ast.ArrayInitData{
				tid:    p.types_reg.tid_unknown()
				exprs:  exprs
				len_id: p.chan_int('${exprs.len}'@(p.code_ast.allocator), pos)
			}
		}
	})
}

// chan_branch_body returns the body of `branch` with the popped object assigned first.
fn (p &Parser) chan_branch_body(branch ast.SelectBranch, obj_tmp string) ast.StmtId {
	if branch.kind != ast.SelectBranchKind.pop_decl && branch.kind != ast.SelectBranchKind.pop_assign {
		return branch.body
	}
	if branch.kind == ast.SelectBranchKind.pop_decl && branch.ident == w.c_ignore_ident {
		return branch.body
	}
	b := p.code_ast.stmt(branch.body)
	if b.kind != .block {
		return branch.body
	}
	block_scope := b.data.block.scope_id
	obj := p.code_ast.make_expr(ast.Expr{
		kind: .ident
		pos:  branch.pos
		data: ast.ExprData{
			ident: ast.IdentData{
				value:    obj_tmp
				scope_id: block_scope
			}
		}
	})
	assign := if branch.kind == ast.SelectBranchKind.pop_decl {
		p.chan_decl(branch.ident, obj, block_scope, branch.pos)
	} else {
		p.chan_expr_stmt(p.code_ast.make_expr(ast.Expr{
			kind: .assign
			pos:  branch.pos
			data: ast.ExprData{
				infix: ast.InfixData{
					left:     branch.left
					operator: token.make(.assign, '=', branch.pos)
					right:    obj
					src_op:   token.make(.assign, '=', branch.pos)
				}
			}
		}), branch.pos)
	}
	body := []ast.StmtId{cap: b.data.block.body.len + 1, @allocator: p.code_ast.allocator}
	body << assign
	for _, sid in b.data.block.body {
		body << sid
	}
	b.data.block.body = body
	p.code_ast.set_stmt(branch.body, b)
	return branch.body
}

// select_for_stmt returns `for select { ... } { <body> }` as `for { <prelude>; if !(<value>) { break }; <body> }`.
fn (p &Parser) select_for_stmt(pos w.Pos, prelude []ast.StmtId, value ast.ExprId, body_id ast.StmtId) ast.StmtId {
	scope_id := p.facts.cur_scope_id()
	brk := p.code_ast.make_stmt(ast.Stmt{
		kind: .break_stmt
		pos:  pos
		data: ast.StmtData{
			scoperef: ast.ScopeRefData{scope_id: scope_id}
		}
	})
	not_value := p.code_ast.make_expr(ast.Expr{
		kind: .prefix
		pos:  pos
		data: ast.ExprData{
			prefix: ast.PrefixData{
				operator: token.make(.not, '!', pos)
				right:    p.code_ast.make_expr(ast.Expr{
					kind: .group
					pos:  pos
					data: ast.ExprData{
						group: ast.GroupData{left: value}
					}
				})
			}
		}
	})
	brk_body := []ast.StmtId{cap: 1, @allocator: p.code_ast.allocator}
	brk_body << brk
	exit_if := p.chan_expr_stmt(p.code_ast.make_expr(ast.Expr{
		kind: .if_expr
		pos:  pos
		data: ast.ExprData{
			if_: ast.IfExprData{
				cond: not_value
				body: p.code_ast.make_stmt(ast.Stmt{
					kind: .block
					pos:  pos
					data: ast.StmtData{
						block: ast.BlockData{
							body:      brk_body
							is_scoped: false
							scope_id:  scope_id
						}
					}
				})
			}
		}
	}), pos)
	body := []ast.StmtId{cap: prelude.len + 1, @allocator: p.code_ast.allocator}
	for _, sid in prelude {
		body << sid
	}
	body << exit_if
	b := p.code_ast.stmt(body_id)
	if b.kind == .block {
		for _, sid in b.data.block.body {
			body << sid
		}
		b.data.block.body = body
		p.code_ast.set_stmt(body_id, b)
	}
	return p.code_ast.make_stmt(ast.Stmt{
		kind: .for_stmt
		pos:  pos
		data: ast.StmtData{
			for_: ast.ForData{
				cond:      p.code_ast.make_expr(ast.Expr{
					kind: .basic_lit
					pos:  pos
					data: ast.ExprData{
						lit: ast.BasicLitData{
							lit_kind: .bool
							value:    'true'
						}
					}
				})
				stmt_body: body_id
				style:     .while
			}
		}
	})
}
