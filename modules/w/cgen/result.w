// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import strings
$import w
$import w.ast
$import w.types

@[inline]
fn is_opt_res(ts &types.Types, t types.TypeId) bool {
	k :: ts.kind_of(t)
	return k == .option || k == .result
}

fn (g &Gen) result_type_name(inner_in types.TypeId) string {
	al := g.allocator
	ts := g.types_reg
	inner := g.resolve_type(inner_in)

	is_void :: ts.is_void(inner)
	id :: if is_void { 'void' } else { mangle('', g.c_type(inner), al) }
	name := 'w_res_${id}'@(al)
	if !g.emitted[name] {
		g.emitted[name] = true
		g.emit_type_by_ident(w.c_builtin_ierror_ident, '')
		if !is_void {
			g.ensure_type_emitted(inner)
		}
		sb := strings.new_builder(128, al)
		sb.writeln('typedef struct ${name} {')
		sb.writeln('\tuint8_t ${c_res_state};')
		sb.writeln('\tw_${w.c_builtin_ierror_ident} ${c_res_err};')
		if !is_void {
			sb.writeln('\t${g.c_decl(inner, c_res_val)};')
		}
		sb.writeln('} ${name};')
		g.types_b.writeln(sb.clone(al))
	}
	return name
}

fn (g &Gen) cur_result_name() ?string {
	if g.cur_ret == types.c_tid_nothing {
		return none
	}
	rec :: g.types_reg.get(g.cur_ret)
	if rec.kind == .option || rec.kind == .result {
		return g.result_type_name(rec.data.wrap.value_type)
	}
	return none
}

// is_ierror returns `true` if `t` is builtin `IError`.
pub fn (g &Gen) is_ierror(t types.TypeId) bool {
	return g.unalias_type(t) == g.unalias_type(g.facts.find_type(w.c_builtin_ierror_ident, w.c_global_ident))
}

fn (g &Gen) gen_result_return(b strings.Builder, stmt ast.Stmt, rt types.TypeId) {
	ts := g.types_reg
	name :: g.result_type_name(ts.unwrap_option_result(rt))
	is_result :: ts.kind_of(rt) == .result
	if stmt.data.es.expr == ast.c_nothing {
		state :: if is_result { c_res_state_ok } else { c_res_state_none }
		g.line(b, 'return (${name}){ .${c_res_state} = ${state} };')
		return
	}
	expr := g.a.expr(stmt.data.es.expr)
	if expr.kind == .nil_lit && expr.is_none {
		g.line(b, 'return (${name}){ .${c_res_state} = ${c_res_state_none} };')
		return
	}
	if g.a.is_error_call(expr) {
		s := g.gen_expr(stmt.data.es.expr)
		g.flush_pending(b)
		g.line(b, 'return (${name}){ .${c_res_state} = ${c_res_state_err}, .${c_res_err} = ${s} };')
		return
	}

	if is_result && g.is_ierror(g.infer(stmt.data.es.expr)) {
		g.line(b, 'return (${name}){ .${c_res_state} = ${c_res_state_err}, .${c_res_err} = ${g.gen_expr(stmt.data.es.expr)} };')
		return
	}

	if expr.kind == .call && expr.data.call.or_block == ast.c_nothing {
		if crt := g.call_return_type(&expr) {
			if is_opt_res(ts, crt) {
				s := g.gen_call_raw(&expr)
				g.flush_pending(b)
				g.line(b, 'return ${s};')
				return
			}
		}
	}
	s :: g.gen_expr(stmt.data.es.expr)
	g.flush_pending(b)
	g.line(b, 'return (${name}){ .${c_res_state} = ${c_res_state_ok}, .${c_res_val} = ${s} };')
}

fn (g &Gen) try_unwrap_decl(b strings.Builder, st ast.Stmt) bool {
	ts := g.types_reg
	s :: st.data.decl
	if s.value == ast.c_nothing {
		return false
	}
	call := g.a.expr(s.value)
	if call.kind != .call {
		return false
	}
	if call.data.call.propagate == .none && call.data.call.or_block == ast.c_nothing {
		return false
	}
	crt := g.call_return_type(&call) or { return false }
	if !is_opt_res(ts, crt) {
		return false
	}
	inner := ts.unwrap_option_result(crt)
	res_name :: g.result_type_name(inner)
	tmp_name := g.new_tmp()
	call_s :: g.gen_call_raw(&call)
	g.flush_pending(b)
	g.line(b, '${res_name} ${tmp_name} = ${call_s};')
	name := g.mangled_var(s.ident)
	is_ignore :: s.ident == '_'
	if !is_ignore {
		g.mark_declared(name)
		g.local_types[s.ident] = inner
		g.line(b, '${g.c_decl(inner, name)};${unused_var_cast(name, s.is_used, g.allocator)}')
	} else {
		name = '(void)0'
	}
	if call.data.call.propagate != .none {
		g.emit_propagate(b, tmp_name)
		if !is_ignore {
			g.line(b, '${name} = ${tmp_name}.${c_res_val};')
		}
		return true
	}
	// `or { ... }` block.
	g.line(b, 'if (${tmp_name}.${c_res_state} != ${c_res_state_ok}) {')
	g.indent++
	g.gen_or_block(b, tmp_name, call.data.call.or_block, if is_ignore { '' } else { name })
	g.indent--
	g.line(b, '} else {')
	g.indent++
	if !is_ignore {
		g.line(b, '${name} = ${tmp_name}.${c_res_val};')
	}
	g.indent--
	g.line(b, '}')
	return true
}

fn (g &Gen) try_discarded_or_call(b strings.Builder, call ast.Expr) bool {
	ts := g.types_reg
	if call.kind != .call {
		return false
	}
	if call.data.call.propagate != .none || call.data.call.or_block == ast.c_nothing {
		return false
	}
	crt := g.call_return_type(&call) or { return false }
	if !is_opt_res(ts, crt) {
		return false
	}
	inner := ts.unwrap_option_result(crt)
	if ts.is_void(inner) {
		return false
	}
	res_name :: g.result_type_name(inner)
	tmp_name :: g.new_tmp()
	call_s :: g.gen_call_raw(&call)
	g.flush_pending(b)
	g.line(b, '${res_name} ${tmp_name} = ${call_s};')
	g.line(b, 'if (${tmp_name}.${c_res_state} != ${c_res_state_ok}) {')
	g.indent++
	g.gen_or_block(b, tmp_name, call.data.call.or_block, '')
	g.indent--
	g.line(b, '}')
	return true
}

fn (g &Gen) flush_pending(b strings.Builder) {
	if g.pending.len == 0 {
		return
	}
	b.write_bytes(g.pending)
	g.pending.clear()
}

fn (g &Gen) unwrap_call_into_temp(call ast.Expr, crt types.TypeId) string {
	al := g.allocator
	ts := g.types_reg
	inner := ts.unwrap_option_result(crt)

	is_void :: ts.is_void(inner)
	res_name :: g.result_type_name(inner)
	tmp_name := g.new_tmp()
	val := if is_void { '(void)0' } else { g.new_tmp() }
	call_s :: g.gen_call_raw(&call)
	pb := strings.new_builder(128, al)
	// NOTE: temps *before* this call (`a() or { 0 } == b() or { 0 }`) should not be flushed into the `or` below
	g.flush_pending(pb)
	g.line(pb, '${res_name} ${tmp_name} = ${call_s};')
	if !is_void {
		g.line(pb, '${g.c_decl(inner, val)};')
	}
	if call.data.call.propagate != .none {
		g.emit_propagate(pb, tmp_name)
		if !is_void {
			g.line(pb, '${val} = ${tmp_name}.${c_res_val};')
		}
	} else {
		g.line(pb, 'if (${tmp_name}.${c_res_state} != ${c_res_state_ok}) {')
		g.indent++
		g.gen_or_block(pb, tmp_name, call.data.call.or_block, if is_void { '' } else { val })
		g.indent--
		g.line(pb, '} else {')
		g.indent++
		if !is_void {
			g.line(pb, '${val} = ${tmp_name}.${c_res_val};')
		}
		g.indent--
		g.line(pb, '}')
	}
	// `or` branch flushed own temps into `pb`
	g.flush_pending(pb)
	g.pending.write_bytes(pb)
	return val
}

fn (g &Gen) emit_propagate(b strings.Builder, tmp_name string) {
	if cur := g.cur_result_name() {
		g.line(b, 'if (${tmp_name}.${c_res_state} != ${c_res_state_ok}) return (${cur}){ .${c_res_state} = ${tmp_name}.${c_res_state}, .${c_res_err} = ${tmp_name}.${c_res_err} };')
	} else {
		// TODO: native W printing...
		g.line(b, 'if (${tmp_name}.${c_res_state} != ${c_res_state_ok}) { fprintf(stderr, "%.*s\\n", (int)${tmp_name}.${c_res_err}.message.len, ${tmp_name}.${c_res_err}.message.str); exit(1); }')
	}
}

// gen_or_block generates `or { ... }` block `or_block` of the result `tmp_name`, `err` is its error.
fn (g &Gen) gen_or_block(b strings.Builder, tmp_name string, or_block ast.StmtId, assign_to string) {
	err_name :: g.mangled_var(w.c_or_err_ident)
	is_err_used :: g.a.stmt(or_block).data.block.is_err_used
	g.line(b, 'w_${w.c_builtin_ierror_ident} ${err_name} = ${tmp_name}.${c_res_err};${unused_var_cast(err_name, is_err_used, g.allocator)}')
	g.gen_branch_body(b, or_block, assign_to)
}
