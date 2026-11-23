// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.types

c_res_ok :: 0 // state of ok option/result fn return
c_res_err :: 1 // state of result fn return with an error
c_res_none :: 2 // state of option fn return with `none`

struct CallRes {
	val Val
	res bool // `true` for option or result
	ret types.TypeId // declared return type
}

fn (g &IRGen) call_expr(id ast.ExprId, e &ast.Expr) Val {
	if e.data.call.is_spawn {
		return g.spawn_call(e)
	}
	cr := g.call_raw(e)
	if !cr.res {
		return cr.val
	}
	inner := g.resolver.resolve_type(g.ts.unwrap_option_result(cr.ret))
	if e.data.call.propagate != .none || e.data.call.or_block != ast.c_nothing {
		return g.unwrap_res(cr, e.data.call.propagate, e.data.call.or_block, inner)
	}
	if g.is_void(inner) {
		return Val{}
	}
	rl := g.opt_res_layout(inner)
	return g.load_val(cr.val.reg, rl.val_off, inner)
}

// call_raw generates the call `e`.
// call_raw does NOT unwrap the result of an option/result fn.
fn (g &IRGen) call_raw(e &ast.Expr) CallRes {
	ts := g.ts
	callee := g.a().expr(e.data.call.left)
	if ast.is_closure_free_call(callee) {
		g.closure_free(e.data.call.exprs[0])
		return CallRes{}
	}
	if callee.kind == .ident && callee.data.ident.value !in g.resolver.local_types {
		if loc := g.lookup(callee.data.ident.value) {
			_ := loc
		} else {
			if key := g.resolver.resolve_fn_key(callee.data.ident.value, callee.data.ident.scope_id) {
				return g.resolved_call(key, e.data.call.exprs)
			}
		}
	} else if callee.kind == .member {
		if key := g.resolver.member_call_key(e.data.call.left, &callee) {
			return g.resolved_call(key, e.data.call.exprs)
		}
	}
	// callee is a fn value
	callee_t := g.base(g.resolver.infer(e.data.call.left))
	crec := ts.get(callee_t)
	target := g.expr(e.data.call.left)
	args := []CallArg{@allocator: g.al}
	// `@[c_abi]` C function pointer (no `context`)
	is_c := crec.kind == .fn_type && crec.data.fnt.is_c_abi
	if is_c && !g.can_call_c_ptr {
		g.error('${g.backend}: calls of C fn pointers are not supported'@(g.al))
		return CallRes{}
	}
	if !is_c {
		args << CallArg{
			reg:  g.ctx()
			kind: .gp
		}
	}
	ret := if crec.kind == .fn_type { crec.data.fnt.return_type } else { types.c_tid_nothing }
	for i, arg in e.data.call.exprs {
		if crec.kind == .fn_type && i < crec.data.fnt.params.len && !crec.data.fnt.params[i].is_variadic {
			pt := g.resolver.promote_ref_param_type(crec.data.fnt.params[i].tid)
			args << g.call_arg(g.coerce_arg(arg, pt), pt)
		} else {
			v := g.expr(arg)
			args << g.call_arg(v, v.tid)
		}
	}
	return g.emit_call(Call{
		kind:       .indirect
		target_reg: target.reg
		is_c:       is_c
	}, args, ret)
}

fn (g &IRGen) call_arg(v Val, t types.TypeId) CallArg {
	kind := g.arg_kind(t)
	if kind == .mem {
		return CallArg{
			reg:  g.materialize(v)
			kind: .mem
			agg:  g.agg_abi(t)
		}
	}
	if kind == .none {
		return CallArg{
			reg:  if v.reg < 0 { g.f.iconst(0) } else { v.reg }
			kind: .gp
		}
	}
	return CallArg{
		reg:      g.convert(v, t).reg
		kind:     kind
		is_64bit: g.is_64bit_int(kind, t)
	}
}

fn (g &IRGen) emit_call(c Call, args []CallArg, ret types.TypeId) CallRes {
	f := g.f
	call := c
	call.args = args
	rt := g.resolver.resolve_type(ret)
	call.ret_kind = g.ret_kind(rt)
	res := Val{
		tid: rt
	}
	match call.ret_kind {
		.gp, .f32, .f64 {
			res.reg = f.new_reg(match call.ret_kind {
				.f32 { .f32 }
				.f64 { .f64 }
				else { .gp }
			})
			call.ret_reg = res.reg
		}
		.mem {
			call.ret_agg = g.ret_abi(rt)
			res.reg = f.slot_addr(f.new_slot(call.ret_agg.size, call.ret_agg.align))
			res.is_addr = true
			call.ret_reg = res.reg
		}
		.none {}
	}
	f.call(call)
	if call.ret_kind == .gp && !g.is_void(rt) {
		// C fns can apparently return narrow integers with undefined upper bits!
		res.reg = g.normalize(res.reg, rt)
	}
	return CallRes{
		val: res
		res: rt > 0 && rt != types.c_tid_nothing && is_opt_res(g.ts, rt)
		ret: rt
	}
}

fn (g &IRGen) resolved_call(key string, arg_ids []ast.ExprId) CallRes {
	fe := g.resolver.find_fn_data(key) or {
		g.error('jit: no fn `${key}`'@(g.al))
		return CallRes{}
	}
	idx := g.fn_entry(key)
	args := []CallArg{@allocator: g.al}
	sym := if fe.foreign_symbol != '' { fe.foreign_symbol } else { fe.value }
	shim := if fe.foreign_lib != '' { g.shim(sym) } else { -1 }
	is_c := fe.foreign_lib != '' && shim < 0
	if !is_c {
		args << CallArg{
			reg:  g.ctx()
			kind: .gp
		}
	}
	for i, arg in arg_ids {
		if i < fe.params.len {
			pt := g.resolver.effective_param_type(fe, i)
			args << g.call_arg(g.coerce_arg(arg, pt), pt)
		} else {
			v := g.expr(arg)
			t := if g.is_float(v.tid) { g.ts.add_primitive(.f64) } else { v.tid }
			args << g.call_arg(v, t)
		}
	}
	if shim >= 0 {
		return g.emit_call(Call{
			kind:     .direct
			fn_index: shim
		}, args, fe.return_tid)
	}
	if idx >= 0 && g.fns[idx].is_extern {
		if g.fns[idx].addr == 0 {
			g.report_missing(sym)
		}
		return g.emit_call(Call{
			kind:        .extern
			addr:        g.fns[idx].addr
			is_c:        true
			is_variadic: arg_ids.len > fe.params.len || sym in c_variadic_syms
			sym:         sym
			lib:         g.foreign_of(fe.value, fe.scope_id).lib
		}, args, fe.return_tid)
	}
	return g.emit_call(Call{
		kind:     .direct
		fn_index: idx
	}, args, fe.return_tid)
}

fn (g &IRGen) call_key_vals(key string, vals []Val) Val {
	fe := g.resolver.find_fn_data(key) or {
		g.error('jit: no fn `${key}`'@(g.al))
		return Val{}
	}
	idx := g.fn_entry(key)
	args := []CallArg{@allocator: g.al}
	args << CallArg{
		reg:  g.ctx()
		kind: .gp
	}
	for i, v in vals {
		pt := if i < fe.params.len { g.resolver.effective_param_type(fe, i) } else { v.tid }
		arg := if i < fe.params.len && g.ts.is_ref(pt) && !g.ts.is_ref(v.tid) {
			Val{
				reg: g.materialize(v)
				tid: pt
			}
		} else {
			v
		}
		args << g.call_arg(arg, pt)
	}
	return g.emit_call(Call{
		kind:     .direct
		fn_index: idx
	}, args, fe.return_tid).val
}

// c_variadic_syms are the variadic C fns that W declares with fixed parameters.
c_variadic_syms :: [16]string{
	'printf',
	'fprintf',
	'sprintf',
	'snprintf',
	'dprintf',
	'sscanf',
	'fscanf',
	'scanf',
	'syscall',
	'open',
	'openat',
	'fcntl',
	'ioctl',
	'execl',
	'execlp',
	'prctl',
}

// extern_call calls the C fn `sym` with the integer arguments `regs`.
pub fn (g &IRGen) extern_call(sym string, regs []int, ret ArgKind) int {
	args := []CallArg{@allocator: g.al}
	shim := g.shim(sym)
	if shim >= 0 {
		args << CallArg{
			reg:  g.ctx()
			kind: .gp
		}
	}
	for r in regs {
		args << CallArg{
			reg:  r
			kind: .gp
		}
	}
	r := if ret == .none { -1 } else { g.f.new_reg(.gp) }
	if shim >= 0 {
		g.f.call(Call{
			kind:     .direct
			fn_index: shim
			args:     args
			ret_kind: ret
			ret_reg:  r
		})
		return r
	}
	addr := g.extern_addr(sym, types.Foreign{})
	if addr == 0 {
		g.error(g.missing_syms[sym] or { 'jit: C symbol `${sym}` not found'@(g.al) })
	}
	g.f.call(Call{
		kind:     .extern
		addr:     addr
		args:     args
		ret_kind: ret
		ret_reg:  r
		is_c:     true
		sym:      sym
	})
	return r
}

// coerce_arg returns the value of the argument `arg` for a parameter of type `ptype`, see `cgen.Gen.coerce_arg`.
fn (g &IRGen) coerce_arg(arg ast.ExprId, ptype types.TypeId) Val {
	ts := g.ts
	pt := g.resolver.resolve_type(ptype)
	at := g.resolver.infer(arg)
	prec := ts.get(pt)
	arec := ts.get(at)
	if prec.kind == .array && arec.kind == .fixed_array {
		// NOTE: W quirk: variadic call passes fixed array to dynamic array parameter as a view
		arr_t := ts.with_refs(pt, 0)
		view := g.temp(arr_t)
		g.f.memzero(view, g.size_of(arr_t))
		n := if arec.data.fa.len < 0 { 0 } else { arec.data.fa.len }
		if n > 0 {
			data := g.addr_of(arg).reg
			df := g.field(arr_t, 'data') or { FieldRef{} }
			g.f.store(view, df.off, data, g.ptr_size())
		}
		for name in [2]string{'len', 'cap'} {
			if fr := g.field(arr_t, name) {
				g.f.store(view, fr.off, g.f.iconst(n), 4)
			}
		}
		if fr := g.field(arr_t, 'elem_size') {
			g.f.store(view, fr.off, g.f.iconst(g.stride_of(prec.data.wrap.value_type)), 4)
		}
		if prec.refs > 0 {
			return Val{
				reg: view
				tid: pt
			}
		}
		return Val{
			reg:     view
			tid:     arr_t
			is_addr: true
		}
	}
	pt_is_ref := ts.is_ref(g.resolver.unalias_type(pt))
	at_is_ref := ts.is_ref(g.resolver.unalias_type(at))
	if pt_is_ref && !at_is_ref && !ts.is_nil(at) {
		if g.resolver.is_from_context(arg) {
			g.owns_ctx = true
		}
		if_id := g.resolver.if_arg(arg)
		if if_id != ast.c_nothing && g.resolver.passes_by_ref(at) {
			// array or map of the taken branch is passed by reference
			return Val{
				reg: g.if_ref(if_id, at)
				tid: pt
			}
		}
		if !g.resolver.is_addressable_arg(arg) {
			v := g.expr(arg)
			return Val{
				reg: g.materialize(v)
				tid: pt
			}
		}
		a := g.addr_of(arg)
		return Val{
			reg: a.reg
			tid: pt
		}
	}
	if !pt_is_ref && at_is_ref {
		p := g.expr(arg)
		return g.load_val(p.reg, 0, ts.unref(at))
	}
	return g.expr(arg)
}

//
// options and results
//

fn (g &IRGen) res_state(res Val) int {
	return g.f.load(.gp, res.reg, 0, 1, false)
}

// unwrap_res returns the value of the option/result fn return `cr`. A failure propagates with `!`/`?`, or `or_block` handles it.
fn (g &IRGen) unwrap_res(cr CallRes, propagate ast.Propagate, or_block ast.StmtId, inner types.TypeId) Val {
	f := g.f
	rl := g.opt_res_layout(inner)
	if propagate != .none {
		g.propagate_res(cr.val)
		if rl.is_void {
			return Val{}
		}
		return g.load_val(cr.val.reg, rl.val_off, inner)
	}
	dst := if rl.is_void { Val{} } else {
		Val{
			reg:     g.temp(inner)
			tid:     inner
			is_addr: true
		}
	}
	ok := f.new_label()
	end := f.new_label()
	f.jz(g.res_state(cr.val), ok)
	g.or_branch(cr.val, rl, or_block, dst)
	f.jmp(end)
	f.label(ok)
	if !rl.is_void {
		g.f.memcpy(dst.reg, f.binop(.add, cr.val.reg, f.iconst(rl.val_off)), g.size_of(inner))
	}
	f.label(end)
	if rl.is_void {
		return Val{}
	}
	return g.load_val(dst.reg, 0, inner)
}

// or_branch generates the `or` block `or_block` of the failed fn return `res`.
fn (g &IRGen) or_branch(res Val, rl OptResLayout, or_block ast.StmtId, dst Val) {
	g.push_scope()
	err_slot := g.f.new_slot(g.size_of(g.ierror_tid), g.align_of(g.ierror_tid))
	g.f.memcpy(g.f.slot_addr(err_slot), g.f.binop(.add, res.reg, g.f.iconst(rl.err_off)), g.size_of(g.ierror_tid))
	g.declare('err', Local{
		slot: err_slot
		tid:  g.ierror_tid
	})
	saved_err := g.resolver.local_types['err'] or { types.TypeId(0) }
	g.resolver.local_types['err'] = g.ierror_tid
	g.branch_body(or_block, dst)
	if saved_err > 0 {
		g.resolver.local_types['err'] = saved_err
	} else {
		g.resolver.local_types.delete('err')
	}
	g.pop_scope()
}

// propagate_res returns the failed option/result `res` from the current fn for `!`/`?`.
fn (g &IRGen) propagate_res(res Val) {
	f := g.f
	ok := f.new_label()
	state := g.res_state(res)
	f.jz(state, ok)
	if g.cur_ret != types.c_tid_nothing && is_opt_res(g.ts, g.cur_ret) {
		cur := g.opt_res_layout(g.resolver.resolve_type(g.ts.unwrap_option_result(g.cur_ret)))
		out := g.f.slot_addr(g.f.new_slot(cur.size, cur.align))
		f.store(out, 0, state, 1)
		src_rl := g.opt_res_layout(g.ierror_tid)
		_ := src_rl
		f.memcpy(f.binop(.add, out, f.iconst(cur.err_off)), f.binop(.add, res.reg, f.iconst(cur.err_off)), g.size_of(g.ierror_tid))
		f.emit(Inst{
			op: .ret
			a:  out
		})
	} else {
		rl := g.opt_res_layout(g.ts.tid_void())
		msg := g.ierror_message(f.binop(.add, res.reg, f.iconst(rl.err_off)))
		g.write_string(2, msg)
		g.write_string(2, g.string_const('\n').reg)
		g.extern_call('exit', [f.iconst(1)], .none)
		f.emit(Inst{
			op: .trap
		})
	}
	f.label(ok)
}

fn (g &IRGen) ierror_message(err int) int {
	fr := g.field(g.ierror_tid, 'message') or {
		FieldRef{
			off: 8
		}
	}
	return g.f.binop(.add, err, g.f.iconst(fr.off))
}

fn (g &IRGen) write_int(fd int, v int) {
	f := g.f
	end := f.binop(.add, f.slot_addr(f.new_slot(24, 8)), f.iconst(24))
	p := f.new_reg(.gp)
	f.mov(p, end)
	neg := f.setcc(.lt, v, f.iconst(0))
	n := f.new_reg(.gp)
	f.mov(n, v)
	positive := f.new_label()
	f.jz(neg, positive)
	f.mov(n, f.unop(.neg, v))
	f.label(positive)
	// digits is written from end of the buffer...
	top := f.new_label()
	f.label(top)
	f.mov(p, f.binop(.sub, p, f.iconst(1)))
	f.store(p, 0, f.binop(.add, f.binop(.urem, n, f.iconst(10)), f.iconst(48)), 1)
	f.mov(n, f.binop(.udiv, n, f.iconst(10)))
	f.jnz(n, top)
	no_sign := f.new_label()
	f.jz(neg, no_sign)
	f.mov(p, f.binop(.sub, p, f.iconst(1)))
	f.store(p, 0, f.iconst(45), 1)
	f.label(no_sign)
	g.extern_call('write', [f.iconst(fd), p, f.binop(.sub, end, p)], .gp)
}

fn (g &IRGen) write_string(fd int, s int) {
	st := g.ts.tid_string()
	str_f := g.field(st, 'str') or { FieldRef{} }
	len_f := g.field(st, 'len') or {
		FieldRef{
			off: 8
		}
	}
	p := g.f.load(.gp, s, str_f.off, g.ptr_size(), false)
	n := g.f.load(.gp, s, len_f.off, 4, false)
	g.extern_call('write', [g.f.iconst(fd), p, n], .gp)
}

fn (g &IRGen) result_return(st ast.Stmt) {
	f := g.f
	ts := g.ts
	rt := g.cur_ret
	inner := g.resolver.resolve_type(ts.unwrap_option_result(rt))
	rl := g.opt_res_layout(inner)
	is_result := ts.kind_of(rt) == .result
	out := f.slot_addr(f.new_slot(rl.size, rl.align))
	f.memzero(out, rl.size)
	if st.data.es.expr == ast.c_nothing {
		f.store(out, 0, f.iconst(if is_result { c_res_ok } else { c_res_none }), 1)
		f.emit(Inst{
			op: .ret
			a:  out
		})
		return
	}
	expr := g.a().expr(st.data.es.expr)
	if expr.kind == .nil_lit && expr.is_none {
		f.store(out, 0, f.iconst(c_res_none), 1)
		f.emit(Inst{
			op: .ret
			a:  out
		})
		return
	}
	if g.a().is_error_call(expr) || (is_result && g.resolver.is_ierror(g.resolver.infer(st.data.es.expr))) {
		v := g.expr(st.data.es.expr)
		f.store(out, 0, f.iconst(c_res_err), 1)
		g.store_val(out, rl.err_off, v, g.ierror_tid)
		f.emit(Inst{
			op: .ret
			a:  out
		})
		return
	}
	if expr.kind == .call && expr.data.call.or_block == ast.c_nothing && expr.data.call.propagate == .none {
		if crt := g.resolver.call_return_type(&expr) {
			if is_opt_res(ts, crt) {
				cr := g.call_raw(&expr)
				src := g.opt_res_layout(g.resolver.resolve_type(ts.unwrap_option_result(crt)))
				f.store(out, 0, g.res_state(cr.val), 1)
				f.memcpy(f.binop(.add, out, f.iconst(rl.err_off)), f.binop(.add, cr.val.reg, f.iconst(src.err_off)), g.size_of(g.ierror_tid))
				if !rl.is_void && !src.is_void {
					f.memcpy(f.binop(.add, out, f.iconst(rl.val_off)), f.binop(.add, cr.val.reg, f.iconst(src.val_off)), g.size_of(inner))
				}
				f.emit(Inst{
					op: .ret
					a:  out
				})
				return
			}
		}
	}
	v := g.expr_as(st.data.es.expr, inner)
	f.store(out, 0, f.iconst(c_res_ok), 1)
	if !rl.is_void {
		g.store_val(out, rl.val_off, v, inner)
	}
	f.emit(Inst{
		op: .ret
		a:  out
	})
}

fn (g &IRGen) return_res_ok_void() {
	rl := g.opt_res_layout(g.resolver.resolve_type(g.ts.unwrap_option_result(g.cur_ret)))
	out := g.f.slot_addr(g.f.new_slot(rl.size, rl.align))
	g.f.memzero(out, rl.size)
	g.f.emit(Inst{
		op: .ret
		a:  out
	})
}

// unwrap_decl generates `x := f() or { ... }` and `x := f()!`.
fn (g &IRGen) unwrap_decl(st ast.Stmt) bool {
	s := st.data.decl
	if s.value == ast.c_nothing {
		return false
	}
	call := g.a().expr(s.value)
	if call.kind != .call || call.data.call.is_spawn {
		return false
	}
	if call.data.call.propagate == .none && call.data.call.or_block == ast.c_nothing {
		return false
	}
	crt := g.resolver.call_return_type(&call) or { return false }
	if !is_opt_res(g.ts, crt) {
		return false
	}
	inner := g.resolver.resolve_type(g.ts.unwrap_option_result(crt))
	v := g.call_expr(s.value, &call)
	if s.ident == w.c_ignore_ident {
		return true
	}
	g.resolver.local_types[s.ident] = inner
	slot := g.f.new_slot(g.size_of(inner), g.align_of(inner))
	g.declare(s.ident, Local{
		slot: slot
		tid:  inner
	})
	g.store_val(g.f.slot_addr(slot), 0, v, inner)
	return true
}

fn (g &IRGen) discarded_or_call(e ast.Expr) bool {
	return false
}

fn (g &IRGen) if_unwrap(e &ast.Expr, dst Val) {
	f := g.f
	ts := g.ts
	cond := g.a().expr(e.data.if.cond)
	if cond.kind != .call {
		g.error('jit: `if x := ...` of no call is not supported')
		return
	}
	cr := g.call_raw(&cond)
	inner := g.resolver.resolve_type(ts.unwrap_option_result(cr.ret))
	rl := g.opt_res_layout(inner)
	els := f.new_label()
	end := f.new_label()
	f.jnz(g.res_state(cr.val), els)
	g.push_scope()
	if e.data.if.unwrap_ident != '_' && !rl.is_void {
		slot := f.new_slot(g.size_of(inner), g.align_of(inner))
		f.memcpy(f.slot_addr(slot), f.binop(.add, cr.val.reg, f.iconst(rl.val_off)), g.size_of(inner))
		g.declare(e.data.if.unwrap_ident, Local{
			slot: slot
			tid:  inner
		})
		g.resolver.local_types[e.data.if.unwrap_ident] = inner
	}
	g.branch_body(e.data.if.body, dst)
	g.pop_scope()
	f.jmp(end)
	f.label(els)
	if e.data.if.else_id != ast.c_nothing {
		g.branch_body(e.data.if.else_id, dst)
	}
	f.label(end)
}

//
// runtime
//

// panic_msg emits a W panic with the message `msg`.
pub fn (g &IRGen) panic_msg(msg string) {
	g.write_string(2, g.string_const('--- W panic ---\n${msg}\n'@(g.al)).reg)
	g.extern_call('exit', [g.f.iconst(1)], .none)
	g.f.emit(Inst{
		op: .trap
	})
}

fn (g &IRGen) panic_index(i int, n int) {
	g.write_string(2, g.string_const('--- W panic ---\narray index ').reg)
	g.write_int(2, i)
	g.write_string(2, g.string_const(' out of range 0..').reg)
	g.write_int(2, n)
	g.write_string(2, g.string_const('\n').reg)
	g.extern_call('exit', [g.f.iconst(1)], .none)
	g.f.emit(Inst{
		op: .trap
	})
}

//
// closures and callbacks
//

// closure returns the fn value of the fn `key` that captures the variables `fd.captures`.
fn (g &IRGen) closure(key string, fd &ast.FnExprData, t types.TypeId) Val {
	f := g.f
	caps := #[string]types.TypeId{@allocator: g.al}
	size := 0
	align := 8
	offs := []int{@allocator: g.al}
	vals := []Val{@allocator: g.al}
	for cap in fd.captures {
		loc := g.lookup(cap.ident) or {
			g.error('jit: captured variable `${cap.ident}` is not a local'@(g.al))
			continue
		}
		ct := loc.tid
		caps[cap.ident] = ct
		field_t := if cap.by_ref { g.ts.ref_up(ct) } else { ct }
		size = align_up(size, g.align_of(field_t))
		offs << size
		size += g.size_of(field_t)
		if g.align_of(field_t) > align {
			align = g.align_of(field_t)
		}
		if cap.by_ref {
			vals << Val{
				reg: g.local_addr(loc)
				tid: field_t
			}
		} else {
			vals << g.load_val(g.local_addr(loc), 0, ct)
		}
	}
	g.capture_types[key] = caps
	idx := g.fn_entry(key)
	env := g.extern_call('malloc', [f.iconst(if size < 8 { 8 } else { size })], .gp)
	for i, v in vals {
		g.store_val(env, offs[i], v, v.tid)
	}
	code := f.new_reg(.gp)
	f.emit(Inst{
		op:  .fn_addr
		dst: code
		aux: idx
	})
	stub := g.new_stub(env, code)
	return Val{
		reg: stub
		tid: t
	}
}

// closure_free frees the closure `f` of `f.free()`, see `StubFreer`.
fn (g &IRGen) closure_free(f ast.ExprId) {
	val := g.expr(f)
	if g.free_stub == nil {
		g.error('${g.backend}: closures can not be freed'@(g.al))
		return
	}
	key := g.resolver.resolve_fn_key(w.c_builtin_closure_freed_fn, w.c_global_ident) or {
		g.error('${g.backend}: no fn `${w.c_builtin_closure_freed_fn}`'@(g.al))
		return
	}
	trap := g.f.new_reg(.gp)
	g.f.emit(Inst{
		op:  .fn_addr
		dst: trap
		aux: g.fn_entry(key)
	})
	g.free_stub(g, val.reg, trap)
}

fn (g &IRGen) new_stub(env int, code int) int {
	return g.make_stub(g, env, code)
}

// c_callback returns a C fn pointer calling the W fn `key` with the `context` of its creation.
fn (g &IRGen) c_callback(key string) int {
	if !g.can_callback {
		g.error('${g.backend}: C callbacks are not supported'@(g.al))
		return g.f.iconst(0)
	}
	fe := g.resolver.find_fn_data(key) or {
		g.error('jit: no fn `${key}`'@(g.al))
		return g.f.iconst(0)
	}
	idx := g.fn_entry(key)
	if idx >= 0 && g.fns[idx].is_extern {
		return g.f.iconst(i64(g.fns[idx].addr))
	}
	cb := g.callback_fn(key, fe, idx)
	// the stub passes a copy of `context` in `r11`
	size := g.size_of(g.context_tid)
	env := g.extern_call('malloc', [g.f.iconst(size)], .gp)
	g.f.memcpy(env, g.ctx(), size)
	code := g.f.new_reg(.gp)
	g.f.emit(Inst{
		op:  .fn_addr
		dst: code
		aux: cb
	})
	return g.new_stub(env, code)
}

// callback_fn returns the index of the C ABI fn calling the W fn `idx` with the `context` in `r11`.
fn (g &IRGen) callback_fn(key string, fe &ast.FnExprData, idx int) int {
	cb_key := '__jit_callback.${key}'@(g.al)
	if cb := g.fn_index[cb_key] {
		return cb
	}
	cb := g.fns.len
	g.fns << FnEntry{
		key: cb_key
	}
	g.fn_index[cb_key] = cb
	saved := g.save_state()
	g.begin_fn(cb_key)
	f := g.f
	f.is_c_entry = true
	f.env_slot = g.ctx_slot
	f.ret_kind = g.ret_kind(fe.return_tid)
	if f.ret_kind == .mem {
		f.ret_agg = g.ret_abi(fe.return_tid)
	}
	args := []CallArg{@allocator: g.al}
	args << CallArg{
		reg:  g.ctx()
		kind: .gp
	}
	for i, _ in fe.params {
		pt := g.resolver.effective_param_type(fe, i)
		kind := g.arg_kind(pt)
		size := if kind == .mem { g.size_of(pt) } else { 8 }
		slot := f.new_slot(if size < 8 { 8 } else { size }, if kind == .mem { g.align_of(pt) } else { 8 })
		f.params << Param{
			kind:     kind
			slot:     slot
			agg:      if kind == .mem { g.agg_abi(pt) } else { AggAbi{} }
			is_64bit: g.is_64bit_int(kind, pt)
		}
		args << g.call_arg(g.load_val(f.slot_addr(slot), 0, pt), pt)
	}
	cr := g.emit_call(Call{
		kind:     .direct
		fn_index: idx
	}, args, fe.return_tid)
	f.emit(Inst{
		op: .ret
		a:  cr.val.reg
	})
	g.fns[cb].func = f
	g.restore_state(saved)
	return cb
}

//
// spawn
//

// spawn_call runs the `spawn`ed call `e` at once, like the VM, and returns its `thread` value.
fn (g &IRGen) spawn_call(e &ast.Expr) Val {
	if !g.can_spawn {
		g.error('${g.backend}: `spawn` is not supported'@(g.al))
		return Val{}
	}
	tt := g.resolver.resolve_type(e.data.call.thread_tid)
	if tt <= 0 {
		g.error('jit: `spawn` without a resolved thread type')
		return Val{}
	}
	cr := g.call_raw(e)
	v := cr.val
	if cr.res {
		inner := g.resolver.resolve_type(g.ts.unwrap_option_result(cr.ret))
		v = if g.is_void(inner) { Val{} } else { g.load_val(cr.val.reg, g.opt_res_layout(inner).val_off, inner) }
	}
	t := g.ts.with_refs(g.base(tt), 0)
	p := g.temp(t)
	g.f.memzero(p, g.size_of(t))
	if fr := g.field(t, w.c_async_thread_result_field) {
		// results outlives the frame. Like the VM, code puts it in memory that is not freed.
		inner := g.ts.unref(g.resolver.resolve_type(fr.tid))
		size := g.size_of(inner)
		cell := g.extern_call('calloc', [g.f.iconst(1), g.f.iconst(if size > 0 { size } else { 8 })], .gp)
		if v.reg >= 0 {
			g.store_val(cell, 0, v, inner)
		}
		g.f.store(p, fr.off, cell, g.ptr_size())
	}
	return Val{
		reg:     p
		tid:     t
		is_addr: true
	}
}
