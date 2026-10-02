// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module parser

import w
import w.ast
import w.token
import w.types

// chan_mark_used marks `chan`, `<-` or `select` as used, which then implicitly `$import`s `async.sync`.
fn (mut p Parser) chan_mark_used() {
	p.facts.code.has_chan = true
	p.dotted_idents[w.c_sync_module] = true
}

// chan_type parses `chan <type>`.
fn (mut p Parser) chan_type() types.Type {
	p.next() // consume `chan`
	p.chan_mark_used()
	return types.Deferred{
		scope_id:  w.c_sync_scope_id
		ident:     w.c_sync_chan_ident
		poly_args: [p.type()]
	}
}

// chan_ident returns an `IdentExpr` of `ident` in the current scope.
fn (mut p Parser) chan_ident(ident string, pos w.Pos) ast.ExprId {
	return p.ast.make_expr(ast.IdentExpr{
		pos:      pos
		value:    ident
		scope_id: p.facts.cur_scope_id()
	})
}

// chan_member returns `<left>.<ident>`.
fn (mut p Parser) chan_member(left ast.ExprId, ident string, pos w.Pos) ast.ExprId {
	return p.ast.make_expr(ast.MemberExpr{
		pos:      pos
		left:     left
		ident:    ident
		scope_id: p.facts.cur_scope_id()
	})
}

// chan_call returns `<left>.<method>(<args>)`.
fn (mut p Parser) chan_call(left ast.ExprId, method string, args []ast.ExprId, pos w.Pos) ast.ExprId {
	return p.ast.make_expr(ast.CallExpr{
		pos:      pos
		callee:   p.chan_member(left, method, pos)
		args:     args
		scope_id: p.facts.cur_scope_id()
	})
}

// chan_decl returns `<ident> := <value>`.
fn (mut p Parser) chan_decl(ident string, value ast.ExprId, scope_id string, pos w.Pos) ast.StmtId {
	return p.ast.make_stmt(ast.DeclStmt{
		pos:      pos
		ident:    ident
		scope_id: scope_id
		value:    value
		hints:    w.Hints.zero()
	})
}

// chan_int returns an integer literal (`-1`, `0`, ...).
fn (mut p Parser) chan_int(value int, pos w.Pos) ast.ExprId {
	return p.ast.make_expr(ast.BasicLitExpr{
		pos:   pos
		kind:  .integer
		value: '${value}'
	})
}

// chan_or_suffix parses an optional `or { ... }`, `!` or `?` after a channel transaction.
fn (mut p Parser) chan_or_suffix(or_block ast.StmtId) (ast.StmtId, bool) {
	if or_block != ast.c_nothing {
		return or_block, false
	}
	if p.cur().kind == .key_or {
		p.next() // consume `or`
		return p.block_stmt(), false
	}
	if p.cur().kind in [.not, .question]! && p.cur().pos().line == p.prev().pos().line {
		p.next() // consume `!` / `?`
		return ast.StmtId(ast.c_nothing), true
	}
	return ast.StmtId(ast.c_nothing), false
}

// chan_init_expr (Prefix/NUD) parses `chan <type>{}` and `chan <type>{cap: <expr>}`.
pub fn chan_init_expr(mut p Parser) ast.ExprId {
	start_pos := p.cur().pos()
	chan_t := p.chan_type()
	elem_type := (chan_t as types.Deferred).poly_args[0]
	p.expect(.lcbr) or {
		return p.error_expr('(${@FILE_LINE}) expected `{` in channel init `chan <type>{}`: ${err.msg()}',
			pos: start_pos.extend(p.cur().pos())
		)
	}
	mut cap := ast.ExprId(ast.c_nothing)
	for !p.check(.rcbr) && !p.done() {
		if p.cur().kind != .ident || p.peek(1).kind != .colon {
			return p.error_expr('(${@FILE_LINE}) channel initializer expects a `${w.c_chan_cap_field}: <expr>` entry',
				pos: start_pos.extend(p.cur().pos())
			)
		}
		key_tok := p.cur()
		p.next() // ident
		p.next() // colon
		value := p.expr(.lowest)
		if key_tok.lexeme != w.c_chan_cap_field {
			return p.error_expr('(${@FILE_LINE}) channel initializer does not accept `${key_tok.lexeme}:` key, use `${w.c_chan_cap_field}`',
				pos: key_tok.pos()
			)
		}
		cap = value
		if p.match(.comma) {
			continue
		}
		break
	}
	p.expect(.rcbr) or {
		return p.error_expr('(${@FILE_LINE}) expected `}` at end of channel init: ${err.msg()}',
			pos: start_pos.extend(p.cur().pos())
		)
	}
	if p.mode == .fmt {
		return p.ast.make_expr(ast.ChanExpr{
			pos:       start_pos
			kind:      .init
			elem_type: elem_type
			cap:       cap
		})
	}
	// `sync.__new_chan.<T>(u32(<cap>))`
	n := p.ast.make_expr(ast.CastExpr{
		pos:          start_pos
		type:         types.Type(types.primitive(.u32))
		expr:         if cap == ast.c_nothing { p.chan_int(0, start_pos) } else { cap }
		is_generated: true
	})
	return p.ast.make_expr(ast.CallExpr{
		pos:       start_pos
		callee:    p.chan_member(p.chan_ident(w.c_sync_module, start_pos), w.c_sync_new_chan_fn,
			start_pos)
		args:      [n]
		scope_id:  p.facts.cur_scope_id()
		poly_args: [elem_type]
	})
}

// arrow_prefix_expr (Prefix/NUD) parses `<-<channel>` (pop) with optional `or { ... }`, `!` or `?`.
pub fn arrow_prefix_expr(mut p Parser) ast.ExprId {
	start_pos := p.cur().pos()
	p.next() // consume `<-`
	p.chan_mark_used()
	ch := p.expr(.prefix)
	mut stolen_or := ast.StmtId(ast.c_nothing)
	// `<-chs[0] or { ... }` the `or` belongs to the pop, not the index
	ch_expr := p.ast.expr(ch)
	if ch_expr is ast.IndexExpr && ch_expr.or_block != ast.c_nothing {
		mut ie := ch_expr
		stolen_or = ie.or_block
		ie.or_block = ast.c_nothing
		p.ast.set_expr(ch, ie)
		p.facts.stats.desugar.index_or_expr--
	}
	or_block, propagate := p.chan_or_suffix(stolen_or)
	if p.mode == .fmt || p.state.in_select_head {
		return p.ast.make_expr(ast.ChanExpr{
			pos:       start_pos
			kind:      .pop
			right:     ch
			or_block:  or_block
			propagate: propagate
		})
	}
	method := if or_block != ast.c_nothing || propagate {
		w.c_chan_option_popval_method
	} else {
		w.c_chan_popval_method
	}
	return p.ast.make_expr(ast.CallExpr{
		pos:       start_pos
		callee:    p.chan_member(ch, method, start_pos)
		scope_id:  p.facts.cur_scope_id()
		or_block:  or_block
		propagate: propagate
	})
}

// arrow_infix_expr (Infix/LED) parses `<channel> <- <expr>` (push) with optional `or { ... }`, `!` or `?`.
pub fn arrow_infix_expr(mut p Parser, left ast.ExprId) ast.ExprId {
	tok := p.cur()
	p.next() // consume `<-`
	p.chan_mark_used()
	right := p.expr(tok.precedence())
	or_block, propagate := p.chan_or_suffix(ast.c_nothing)
	if p.mode == .fmt || p.state.in_select_head {
		return p.ast.make_expr(ast.ChanExpr{
			pos:       tok.pos()
			kind:      .push
			left:      left
			right:     right
			or_block:  or_block
			propagate: propagate
		})
	}
	method := if or_block != ast.c_nothing || propagate {
		w.c_chan_option_pushval_method
	} else {
		w.c_chan_pushval_method
	}
	return p.ast.make_expr(ast.CallExpr{
		pos:       tok.pos()
		callee:    p.chan_member(left, method, tok.pos())
		args:      [right]
		scope_id:  p.facts.cur_scope_id()
		or_block:  or_block
		propagate: propagate
	})
}

// chan_guard_pop turns the `<-ch` of `if x := <-ch {` into the option pop.
fn (mut p Parser) chan_guard_pop(cond ast.ExprId) {
	call := p.ast.expr(cond)
	if call !is ast.CallExpr {
		return
	}
	callee := p.ast.expr((call as ast.CallExpr).callee)
	if callee is ast.MemberExpr && callee.ident == w.c_chan_popval_method {
		mut me := callee
		me.ident = w.c_chan_guard_popval_method
		p.ast.set_expr((call as ast.CallExpr).callee, me)
	}
}

// select_expr (Prefix/NUD) parses `select { <branches> }`.
//
// The branches are `x := <-ch {`, `x = <-ch {`, `ch <- x {`, a timeout `<expr> {` or `else {`.
// The `select` is desugared to statements calling `sync.channel_select`, collected in `p.state.prelude`,
// and its value, `false` if all channels are closed.
pub fn select_expr(mut p Parser) ast.ExprId {
	start_pos := p.cur().pos()
	p.next() // consume `select`
	p.chan_mark_used()
	p.expect(.lcbr) or {
		return p.error_expr('(${@FILE_LINE}) expected `{` after `select`: ${err.msg()}',
			pos: start_pos
		)
	}
	mut branches := []ast.SelectBranch{}
	mut has_else := false
	mut has_timeout := false
	for !p.check(.rcbr) && !p.done() {
		branch_pos := p.cur().pos()
		mut branch := ast.SelectBranch{
			pos: branch_pos
		}
		if p.cur().kind == .key_else {
			if has_timeout {
				p.errors << p.make_w_error('timeout `> t` and `else` are mutually exclusive `select` keys',
					pos: branch_pos
				)
			}
			if has_else {
				p.errors << p.make_w_error('at most one `else` branch allowed in `select` block',
					pos: branch_pos
				)
			}
			p.next() // consume `else`
			branch.kind = .else
			has_else = true
		} else {
			saved_in_select_head := p.state.in_select_head
			p.state.in_select_head = true
			if p.cur().kind == .ident && p.peek(1).kind == .decl_assign {
				branch.kind = .pop_decl
				branch.ident = p.cur().lexeme
				p.next() // consume ident
				p.next() // consume `:=`
				branch.expr = p.expr(.lowest)
			} else {
				expr_id := p.expr(.lowest)
				expr := p.ast.expr(expr_id)
				if expr is ast.AssignExpr && expr.src_op.kind == .assign {
					branch.kind = .pop_assign
					branch.left = expr.left
					branch.expr = expr.right
				} else if expr is ast.ChanExpr && expr.kind == .push {
					branch.kind = .push
					branch.expr = expr_id
				} else {
					if has_else {
						p.errors << p.make_w_error('`else` and timeout value are mutually exclusive `select` keys',
							pos: branch_pos
						)
					}
					if has_timeout {
						p.errors << p.make_w_error('at most one timeout branch allowed in `select` block',
							pos: branch_pos
						)
					}
					branch.kind = .timeout
					branch.expr = expr_id
					has_timeout = true
				}
			}
			p.state.in_select_head = saved_in_select_head
			if branch.kind in [.pop_decl, .pop_assign]! {
				pop := p.ast.expr(branch.expr)
				if pop !is ast.ChanExpr || (pop as ast.ChanExpr).kind != .pop {
					p.errors << p.make_w_error('select key: receive expression expected',
						pos: branch_pos
					)
					branch.kind = .timeout
				}
			}
		}
		branch.body = p.block_stmt()
		branches << branch
	}
	p.expect(.rcbr) or {
		return p.error_expr('(${@FILE_LINE}) expected `}` at end of `select`: ${err.msg()}',
			pos: start_pos
		)
	}
	if p.mode == .fmt {
		return p.ast.make_expr(ast.ChanExpr{
			pos:      start_pos
			kind:     .select
			branches: branches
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
fn (mut p Parser) desugar_select(pos w.Pos, branches []ast.SelectBranch) ast.ExprId {
	prefix := '${w.c_select_tmp_prefix}${p.state.selects}_'
	p.state.selects++
	scope_id := p.facts.cur_scope_id()
	mut prelude := []ast.StmtId{}
	mut chans := []ast.ExprId{}
	mut dirs := []ast.ExprId{}
	mut objs := []ast.ExprId{}
	mut obj_idents := []string{cap: branches.len}
	mut timeout := ast.ExprId(ast.c_nothing)
	mut has_else := false
	for branch in branches {
		if branch.kind == .else {
			has_else = true
			obj_idents << ''
			continue
		}
		if branch.kind == .timeout {
			timeout = branch.expr
			obj_idents << ''
			continue
		}
		ce := p.ast.expr(branch.expr) as ast.ChanExpr
		ch_tmp := '${prefix}ch_${chans.len}'
		obj_tmp := '${prefix}obj_${chans.len}'
		is_push := branch.kind == .push
		prelude << p.chan_decl(ch_tmp, if is_push { ce.left } else { ce.right }, scope_id,
			branch.pos)
		obj_value := if is_push {
			p.chan_call(p.chan_ident(ch_tmp, branch.pos), w.c_chan_elem_method, [
				ce.right,
			], branch.pos)
		} else {
			p.chan_call(p.chan_ident(ch_tmp, branch.pos), w.c_chan_zero_elem_method, [],
				branch.pos)
		}
		prelude << p.chan_decl(obj_tmp, obj_value, scope_id, branch.pos)
		chans << p.chan_member(p.chan_ident(ch_tmp, branch.pos), w.c_chan_channel_field,
			branch.pos)
		direction := p.chan_member(p.chan_ident(w.c_sync_module, branch.pos), w.c_sync_direction_ident,
			branch.pos)
		dirs << p.chan_member(direction, if is_push { 'push' } else { 'pop' }, branch.pos)
		addr := p.ast.make_expr(ast.PrefixExpr{
			pos:      branch.pos
			operator: token.make(.amp, '&', branch.pos)
			right:    p.chan_ident(obj_tmp, branch.pos)
		})
		objs << p.ast.make_expr(ast.CastExpr{
			pos:          branch.pos
			type:         types.c_type_void.with_refs(1)
			expr:         addr
			is_generated: true
		})
		obj_idents << obj_tmp
	}
	chan_t := types.Type(types.Deferred{
		scope_id: w.c_sync_scope_id
		ident:    w.c_sync_channel_ident
	}).with_refs(1)
	dir_t := types.Type(types.Deferred{
		scope_id: w.c_sync_scope_id
		ident:    w.c_sync_direction_ident
	})
	chs_tmp := '${prefix}chs'
	dirs_tmp := '${prefix}dirs'
	objs_tmp := '${prefix}objs'
	idx_tmp := '${prefix}idx'
	prelude << p.chan_decl(chs_tmp, p.chan_array(chans, chan_t, pos), scope_id, pos)
	prelude << p.chan_decl(dirs_tmp, p.chan_array(dirs, dir_t, pos), scope_id, pos)
	prelude << p.chan_decl(objs_tmp, p.chan_array(objs, types.c_type_void.with_refs(1),
		pos), scope_id, pos)
	timeout_expr := if timeout != ast.c_nothing {
		timeout
	} else if has_else {
		p.chan_int(0, pos)
	} else {
		// `time.infinite`
		p.ast.make_expr(ast.CastExpr{
			pos:          pos
			type:         types.Type(types.primitive(.i64))
			expr:         p.ast.make_expr(ast.BasicLitExpr{
				pos:   pos
				kind:  .integer
				value: '${w.c_i64_max}'
			})
			is_generated: true
		})
	}
	select_call := p.ast.make_expr(ast.CallExpr{
		pos:      pos
		callee:   p.chan_member(p.chan_ident(w.c_sync_module, pos), w.c_sync_channel_select_fn,
			pos)
		args:     [p.chan_ident(chs_tmp, pos), p.chan_ident(dirs_tmp, pos),
			p.chan_ident(objs_tmp, pos), timeout_expr]
		scope_id: scope_id
	})
	prelude << p.chan_decl(idx_tmp, select_call, scope_id, pos)
	for tmp in [objs_tmp, dirs_tmp, chs_tmp] {
		prelude << p.ast.make_stmt(ast.ExprStmt{
			pos:  pos
			expr: p.chan_call(p.chan_ident(tmp, pos), w.c_array_free_method, [], pos)
		})
	}
	// `if __select_N_idx == <i> { ... } else if ...`
	mut conds := []ast.ExprId{cap: branches.len}
	mut bodies := []ast.StmtId{cap: branches.len}
	mut event_idx := 0
	for i, branch in branches {
		value := if branch.kind in [.else, .timeout]! {
			-1
		} else {
			event_idx++
			event_idx - 1
		}
		conds << p.ast.make_expr(ast.InfixExpr{
			pos:      branch.pos
			left:     p.chan_ident(idx_tmp, branch.pos)
			operator: token.make(.eq, '==', branch.pos)
			right:    p.chan_int(value, branch.pos)
		})
		bodies << p.chan_branch_body(branch, obj_idents[i])
	}
	if branches.len > 0 {
		mut elseif := []ast.ElseIf{cap: branches.len - 1}
		for i in 1 .. branches.len {
			elseif << ast.ElseIf{
				pos:  branches[i].pos
				cond: conds[i]
				body: bodies[i]
			}
		}
		prelude << p.ast.make_stmt(ast.ExprStmt{
			pos:  pos
			expr: p.ast.make_expr(ast.IfExpr{
				pos:    pos
				cond:   conds[0]
				body:   bodies[0]
				elseif: elseif
			})
		})
	}
	p.state.prelude << prelude
	value := p.ast.make_expr(ast.InfixExpr{
		pos:      pos
		left:     p.chan_ident(idx_tmp, pos)
		operator: token.make(.ne, '!=', pos)
		right:    p.chan_int(-2, pos)
	})
	p.state.select_values[value] = true
	return value
}

// chan_array returns `[<exprs>]` or `[]<elem_type>{}` if `exprs` is empty.
fn (mut p Parser) chan_array(exprs []ast.ExprId, elem_type types.Type, pos w.Pos) ast.ExprId {
	p.facts.stats.desugar.array_init_expr++
	if exprs.len == 0 {
		return p.ast.make_expr(ast.ArrayInitExpr{
			pos:  pos
			type: elem_type
		})
	}
	return p.ast.make_expr(ast.ArrayInitExpr{
		pos:   pos
		type:  types.c_type_unknown
		exprs: exprs
		len:   p.chan_int(exprs.len, pos)
	})
}

// chan_branch_body returns the body of `branch` with the popped object assigned first.
fn (mut p Parser) chan_branch_body(branch ast.SelectBranch, obj_tmp string) ast.StmtId {
	if branch.kind !in [.pop_decl, .pop_assign]! {
		return branch.body
	}
	block := p.ast.stmt(branch.body)
	if block !is ast.BlockStmt {
		return branch.body
	}
	mut b := block as ast.BlockStmt
	obj := p.ast.make_expr(ast.IdentExpr{
		pos:      branch.pos
		value:    obj_tmp
		scope_id: b.scope_id
	})
	assign := if branch.kind == .pop_decl {
		if branch.ident == w.c_ignore_ident {
			return branch.body
		}
		p.chan_decl(branch.ident, obj, b.scope_id, branch.pos)
	} else {
		p.ast.make_stmt(ast.ExprStmt{
			pos:  branch.pos
			expr: p.ast.make_expr(ast.AssignExpr{
				pos:      branch.pos
				left:     branch.left
				operator: token.make(.assign, '=', branch.pos)
				right:    obj
				src_op:   token.make(.assign, '=', branch.pos)
			})
		})
	}
	b.body.insert(0, assign)
	p.ast.set_stmt(branch.body, b)
	return branch.body
}

// select_for_stmt returns `for select { ... } { <body> }` as `for { <prelude>; if !(<value>) { break }; <body> }`.
fn (mut p Parser) select_for_stmt(pos w.Pos, prelude []ast.StmtId, value ast.ExprId, body_id ast.StmtId) ast.StmtId {
	scope_id := p.facts.cur_scope_id()
	brk := p.ast.make_stmt(ast.BreakStmt{
		pos:      pos
		scope_id: scope_id
	})
	not_value := p.ast.make_expr(ast.PrefixExpr{
		pos:      pos
		operator: token.make(.not, '!', pos)
		right:    p.ast.make_expr(ast.GroupExpr{
			pos:  pos
			expr: value
		})
	})
	exit_if := p.ast.make_stmt(ast.ExprStmt{
		pos:  pos
		expr: p.ast.make_expr(ast.IfExpr{
			pos:  pos
			cond: not_value
			body: p.ast.make_stmt(ast.BlockStmt{
				pos:       pos
				body:      [brk]
				is_scoped: false
				scope_id:  scope_id
			})
		})
	})
	mut body := prelude.clone()
	body << exit_if
	body_stmt := p.ast.stmt(body_id)
	if body_stmt is ast.BlockStmt {
		body << body_stmt.body
		p.ast.set_stmt(body_id, ast.BlockStmt{
			...body_stmt
			body: body
		})
	}
	return p.ast.make_stmt(ast.ForStmt{
		pos:   pos
		cond:  p.ast.make_expr(ast.BasicLitExpr{
			pos:   pos
			kind:  .bool
			value: 'true'
		})
		body:  body_id
		style: .while
	})
}
