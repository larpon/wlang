// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cgen

import strings
import w
import w.ast
import w.types

fn is_opt_res(t types.Type) bool {
	return t is types.OptionType || t is types.ResultType
}

fn (mut g Gen) result_type_name(inner_in types.Type) string {
	inner := g.resolve_type(inner_in)

	is_void := inner.is_void()
	id := if is_void { 'void' } else { mangle('', g.c_type(inner)) }
	name := 'w_res_${id}'
	if !g.emitted[name] {
		g.emitted[name] = true
		if !is_void {
			g.ensure_type_emitted(inner)
		}
		mut sb := strings.new_builder(128)
		sb.writeln('typedef struct ${name} {')
		sb.writeln('\tuint8_t ${c_res_state};')
		sb.writeln('\tw_${w.c_builtin_ierror_ident} ${c_res_err};')
		if !is_void {
			sb.writeln('\t${g.c_decl(inner, c_res_val)};')
		}
		sb.writeln('} ${name};')
		g.types_b.writeln(sb.str())
	}
	return name
}

fn (mut g Gen) cur_result_name() ?string {
	rt := g.cur_ret or { return none }
	if rt is types.OptionType {
		return g.result_type_name(rt.value_type)
	}
	if rt is types.ResultType {
		return g.result_type_name(rt.value_type)
	}
	return none
}

fn (mut g Gen) gen_result_return(mut b strings.Builder, stmt ast.ReturnStmt, rt types.Type) {
	name := g.result_type_name(rt.unwrap_option_result())
	if stmt.expr == ast.c_nothing {
		state := if rt is types.ResultType { c_res_state_ok } else { c_res_state_none }
		g.line(mut b, 'return (${name}){ .${c_res_state} = ${state} };')
		return
	}
	expr := g.a.expr(stmt.expr)
	if expr.is_none() {
		g.line(mut b, 'return (${name}){ .${c_res_state} = ${c_res_state_none} };')
		return
	}
	if expr.is_error_call(g.a) {
		s := g.gen_expr(stmt.expr)
		g.flush_pending(mut b)
		g.line(mut b, 'return (${name}){ .${c_res_state} = ${c_res_state_err}, .${c_res_err} = ${s} };')
		return
	}

	if rt is types.ResultType && expr is ast.IdentExpr && expr.value == w.c_or_err_ident {
		g.line(mut b, 'return (${name}){ .${c_res_state} = ${c_res_state_err}, .${c_res_err} = ${g.gen_expr(stmt.expr)} };')
		return
	}

	if expr is ast.CallExpr && expr.or_block == ast.c_nothing {
		if crt := g.call_return_type(expr) {
			if is_opt_res(crt) {
				s := g.gen_call_raw(expr)
				g.flush_pending(mut b)
				g.line(mut b, 'return ${s};')
				return
			}
		}
	}
	s := g.gen_expr(stmt.expr)
	g.flush_pending(mut b)
	g.line(mut b, 'return (${name}){ .${c_res_state} = ${c_res_state_ok}, .${c_res_val} = ${s} };')
}

fn (mut g Gen) try_unwrap_decl(mut b strings.Builder, s ast.DeclStmt) bool {
	if s.value == ast.c_nothing {
		return false
	}
	val := g.a.expr(s.value)
	if val !is ast.CallExpr {
		return false
	}
	call := val as ast.CallExpr
	if !call.propagate && call.or_block == ast.c_nothing {
		return false
	}
	crt := g.call_return_type(call) or { return false }
	if !is_opt_res(crt) {
		return false
	}
	inner := crt.unwrap_option_result()
	res_name := g.result_type_name(inner)
	tmp := g.new_tmp()
	call_s := g.gen_call_raw(call)
	g.flush_pending(mut b)
	g.line(mut b, '${res_name} ${tmp} = ${call_s};')
	mut name := mangle(c_prefix_var, s.ident)
	is_ignore := s.ident == '_'
	if !is_ignore {
		g.mark_declared(name)
		g.line(mut b, '${g.c_decl(inner, name)};')
	} else {
		name = '(void)0'
	}
	if call.propagate {
		g.emit_propagate(mut b, tmp)
		if !is_ignore {
			g.line(mut b, '${name} = ${tmp}.${c_res_val};')
		}
		return true
	}
	// `or { ... }` block.
	g.line(mut b, 'if (${tmp}.${c_res_state} != ${c_res_state_ok}) {')
	g.indent++
	g.line(mut b, 'w_${w.c_builtin_ierror_ident} wv_err = ${tmp}.${c_res_err};')
	assign := if is_ignore { '' } else { name }
	g.gen_branch_body(mut b, call.or_block, assign)
	g.indent--
	g.line(mut b, '} else {')
	g.indent++
	if !is_ignore {
		g.line(mut b, '${name} = ${tmp}.${c_res_val};')
	}
	g.indent--
	g.line(mut b, '}')
	return true
}

fn (mut g Gen) try_discarded_or_call(mut b strings.Builder, e ast.Expr) bool {
	if e !is ast.CallExpr {
		return false
	}
	call := e as ast.CallExpr
	if call.propagate || call.or_block == ast.c_nothing {
		return false
	}
	crt := g.call_return_type(call) or { return false }
	if !is_opt_res(crt) {
		return false
	}
	inner := crt.unwrap_option_result()
	if inner.is_void() {
		return false
	}
	res_name := g.result_type_name(inner)
	tmp := g.new_tmp()
	call_s := g.gen_call_raw(call)
	g.flush_pending(mut b)
	g.line(mut b, '${res_name} ${tmp} = ${call_s};')
	g.line(mut b, 'if (${tmp}.${c_res_state} != ${c_res_state_ok}) {')
	g.indent++
	g.line(mut b, 'w_${w.c_builtin_ierror_ident} wv_err = ${tmp}.${c_res_err};')
	g.gen_branch_body(mut b, call.or_block, '')
	g.indent--
	g.line(mut b, '}')
	return true
}

fn (mut g Gen) flush_pending(mut b strings.Builder) {
	if g.pending.len == 0 {
		return
	}
	b.write_string(g.pending.str())
	g.pending = strings.new_builder(256)
}

fn (mut g Gen) unwrap_call_into_temp(call ast.CallExpr, crt types.Type) string {
	inner := crt.unwrap_option_result()

	is_void := inner.is_void()
	res_name := g.result_type_name(inner)
	tmp := g.new_tmp()
	val := if is_void { '(void)0' } else { g.new_tmp() }
	call_s := g.gen_call_raw(call)
	// NOTE: temps *before* this call (`a() or { 0 } == b() or { 0 }`) should not be flushed into the `or` below
	prior := g.pending.str()
	g.pending = strings.new_builder(256)
	mut pb := strings.new_builder(128)
	pb.write_string(prior)
	g.line(mut pb, '${res_name} ${tmp} = ${call_s};')
	if !is_void {
		g.line(mut pb, '${g.c_decl(inner, val)};')
	}
	if call.propagate {
		g.emit_propagate(mut pb, tmp)
		if !is_void {
			g.line(mut pb, '${val} = ${tmp}.${c_res_val};')
		}
	} else {
		g.line(mut pb, 'if (${tmp}.${c_res_state} != ${c_res_state_ok}) {')
		g.indent++
		g.line(mut pb, 'w_${w.c_builtin_ierror_ident} wv_err = ${tmp}.${c_res_err};')
		g.gen_branch_body(mut pb, call.or_block, if is_void { '' } else { val })
		g.indent--
		g.line(mut pb, '} else {')
		g.indent++
		if !is_void {
			g.line(mut pb, '${val} = ${tmp}.${c_res_val};')
		}
		g.indent--
		g.line(mut pb, '}')
	}
	// `or` branch flushed own temps into `pb`
	g.flush_pending(mut pb)
	g.pending.write_string(pb.str())
	return val
}

fn (mut g Gen) emit_propagate(mut b strings.Builder, tmp string) {
	if cur := g.cur_result_name() {
		g.line(mut b, 'if (${tmp}.${c_res_state} != ${c_res_state_ok}) return (${cur}){ .${c_res_state} = ${tmp}.${c_res_state}, .${c_res_err} = ${tmp}.${c_res_err} };')
	} else {
		// TODO: native W printing...
		g.line(mut b, 'if (${tmp}.${c_res_state} != ${c_res_state_ok}) { fprintf(stderr, "%.*s\\n", (int)${tmp}.${c_res_err}.message.len, ${tmp}.${c_res_err}.message.str); exit(1); }')
	}
}
