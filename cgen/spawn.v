// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cgen

import strings
import w
import w.ast
import w.types

struct SpawnTarget {
	c_name       string // C function to call
	fn_type      types.FnType
	param_types  []string     // C types of arguments (in call order)
	param_wtypes []types.Type // declared W types of the parameters, `void` for an argument without one
	by_ref       []bool       // the parameter is a value `array`/`map` passed by reference
	ret_type     string       // C type of value the call returns (`void` = none)
	fn_key       string       // W fn key behind `c_name`
}

fn (mut g Gen) gen_spawn(e ast.CallExpr) string {
	thread_type := e.thread_type.get() or { return '0 /* spawn without a resolved thread type */' }

	thread_c := g.c_type(thread_type)
	is_void := thread_type.with_refs(0).ident() == w.c_async_void_thread_ident

	target := g.spawn_target(e) or { return '0 /* spawn of an unsupported call */' }

	id := g.new_tmp()
	arg_struct := 'w_spawn_arg${id}'
	wrapper := 'w_spawn_wrap${id}'
	by_value := target.c_name == ''

	// argument struct
	mut tb := strings.new_builder(256)
	tb.writeln('typedef struct ${arg_struct} {')
	// parent stack `context`
	tb.writeln('\t${c_ty_context}* ctx;')
	tb.writeln('\tatomic_int* ready;')
	if by_value {
		tb.writeln('\t${g.fnptr_type(target.fn_type, 'fn')};')
	}
	for i, at in target.param_types {
		tb.writeln('\t${at} a${i};')
	}
	if !is_void {
		tb.writeln('\t${target.ret_type}* ret;')
	}
	tb.writeln('} ${arg_struct};')
	g.types_b.write_string(tb.str())

	// wrapper
	mut call_args := [c_ctx_var]
	for i, _ in target.param_types {
		call_args << if target.by_ref[i] { '&a->a${i}' } else { 'a->a${i}' }
	}
	callee := if by_value { 'a->fn' } else { target.c_name }
	mut fb := strings.new_builder(256)
	g.protos.writeln('static void* ${wrapper}(void* p);')
	fb.writeln('static void* ${wrapper}(void* p) {')
	fb.writeln('\t${arg_struct}* a = (${arg_struct}*)p;')
	fb.writeln('\t${c_ty_context} ${c_ctx_own_var} = *a->ctx;')
	fb.writeln('\t${c_ty_context}* ${c_ctx_var} = &${c_ctx_own_var};')
	fb.writeln('\t(void)${c_ctx_var};')
	// NOTE: like passed `context`s, threads get their own temp/error arenas (shared ones are not thread safe)
	arena_fn := g.unique_fn_c_name('${w.c_mem_scope_id}.${w.c_mem_thread_arena_fn}')
	arena_end_fn := g.unique_fn_c_name('${w.c_mem_scope_id}.${w.c_mem_thread_arena_end_fn}')
	arenas := ['${c_ctx_own_var}.${c_field(w.c_temp_allocator_field)}',
		'${c_ctx_own_var}.${c_field(w.c_error_allocator_field)}']
	for arena in arenas {
		fb.writeln('\t${arena} = ${arena_fn}(${c_ctx_var}, ${arena});')
	}
	fb.writeln('\tatomic_store_explicit(a->ready, 1, memory_order_release);')
	if is_void {
		fb.writeln('\t${callee}(${call_args.join(', ')});')
	} else {
		fb.writeln('\t*(a->ret) = ${callee}(${call_args.join(', ')});')
	}
	for arena in arenas {
		fb.writeln('\t${arena_end_fn}(${c_ctx_var}, ${arena});')
	}
	fb.writeln('\tfree(a);')
	fb.writeln('\treturn (void*)0;')
	fb.writeln('}')
	g.fns.write_string(fb.str())

	ctx_var := '${id}_arg'
	ready_var := '${id}_ready'
	ret_var := '${id}_ret'
	handle_var := '${id}_h'
	mut pb := strings.new_builder(256)
	g.line(mut pb, '${arg_struct}* ${ctx_var} = (${arg_struct}*)malloc(sizeof(${arg_struct}));')
	g.line(mut pb, 'atomic_int ${ready_var} = 0;')
	g.line(mut pb, '${ctx_var}->ctx = ${c_ctx_var};')
	g.line(mut pb, '${ctx_var}->ready = &${ready_var};')
	if by_value {
		g.line(mut pb, '${ctx_var}->fn = ${g.gen_expr(e.callee)};')
	}
	for i, arg in e.args {
		g.line(mut pb, '${ctx_var}->a${i} = ${g.spawn_arg(target, i, arg)};')
	}
	if !is_void {
		g.line(mut pb, '${target.ret_type}* ${ret_var} = (${target.ret_type}*)malloc(sizeof(${target.ret_type}));')
		g.line(mut pb, '${ctx_var}->ret = ${ret_var};')
	}
	start := g.unique_fn_c_name('${w.c_async_scope_id}.${w.c_async_thread_start_fn}')
	handle_type := mangle(c_prefix_type, w.c_async_handle_ident)
	g.line(mut pb, '${handle_type} ${handle_var}_raw = ${start}(${c_ctx_var}, (void*)${wrapper}, (void*)${ctx_var});')
	g.line(mut pb, 'uintptr_t ${handle_var} = ${handle_var}_raw.${c_field(w.c_async_thread_handle_field)};')

	g.line(mut pb, 'if (${handle_var} != 0) {')
	g.line(mut pb, '\twhile (!atomic_load_explicit(&${ready_var}, memory_order_acquire)) {')
	yield_fn := g.unique_fn_c_name('${w.c_async_scope_id}.${w.c_async_yield_fn}')
	g.line(mut pb, '\t\t${yield_fn}(${c_ctx_var});')
	g.line(mut pb, '\t}')
	g.line(mut pb, '}')
	g.pending.write_string(pb.str())

	handle_field := c_field(w.c_async_thread_handle_field)
	if is_void {
		return '((${thread_c}){ .${handle_field} = ${handle_var} })'
	}
	result_field := c_field(w.c_async_thread_result_field)
	return '((${thread_c}){ .${handle_field} = ${handle_var}, .${result_field} = ${ret_var} })'
}

fn (mut g Gen) spawn_target(e ast.CallExpr) ?SpawnTarget {
	mut wtypes := []types.Type{cap: e.args.len}
	mut by_ref := []bool{cap: e.args.len}
	mut c_name := ''
	mut fn_type := types.FnType{}
	mut ret_type := c_ty_void
	key := g.spawn_callee_key(e)
	if key != '' {
		fe := g.find_fn(key)?
		c_name = g.unique_fn_c_name(key)
		if rt := fe.return_type.get() {
			ret_type = g.c_type(rt)
		}
		for i, _ in e.args {
			if i >= fe.params.len {
				wtypes << types.Void{}
				by_ref << false
				continue
			}
			p := fe.params[i]
			wtypes << p.type
			// NOTE: foreign fns and variadics take the type as declared
			by_ref << (!fe.foreign.present && !p.is_variadic && g.passes_by_ref(p.type))
		}
	} else {
		ft := g.resolve_type(g.infer(e.callee)).unwrap_alias()
		if ft !is types.FnType {
			return none
		}
		fn_type = ft as types.FnType
		if rt := fn_type.return_type.get() {
			ret_type = g.c_type(rt)
		}
		for i, _ in e.args {
			if i >= fn_type.params.len || fn_type.params[i].is_variadic {
				wtypes << types.Void{}
				by_ref << false
				continue
			}
			wtypes << fn_type.params[i].type
			by_ref << g.passes_by_ref(fn_type.params[i].type)
		}
	}
	mut param_types := []string{cap: e.args.len}
	for t in wtypes {
		param_types << if t is types.Void { '${c_ty_void}*' } else { g.c_type(t) }
	}
	return SpawnTarget{
		c_name:       c_name
		fn_type:      fn_type
		param_types:  param_types
		param_wtypes: wtypes
		by_ref:       by_ref
		ret_type:     ret_type
		fn_key:       key
	}
}

fn (mut g Gen) spawn_callee_key(e ast.CallExpr) string {
	callee := g.a.expr(e.callee)
	if callee is ast.IdentExpr {
		return g.resolve_fn_key(callee.value, callee.scope_id) or { '' }
	}
	if callee is ast.MemberExpr {
		return g.member_call_key(e.callee, callee) or { '' }
	}
	return ''
}

// spawn_arg returns the C value of argument `i` as the thread's argument struct holds it.
fn (mut g Gen) spawn_arg(target SpawnTarget, i int, arg ast.ExprId) string {
	t := target.param_wtypes[i]
	if t is types.Void {
		return g.gen_expr(arg)
	}
	return g.coerce_arg(arg, t)
}

fn (mut g Gen) gen_discarded_spawn(mut b strings.Builder, e ast.CallExpr) {
	s := g.gen_spawn(e)
	g.flush_pending(mut b)
	tmp := g.new_tmp()
	thread_type := e.thread_type.get() or {
		g.line(mut b, '${s};')
		return
	}

	g.line(mut b, '${g.c_type(thread_type)} ${tmp} = ${s};')
	detach := g.unique_fn_c_name('${w.c_async_scope_id}.${w.c_async_thread_detach_fn}')
	handle_field := c_field(w.c_async_thread_handle_field)
	handle_type := mangle(c_prefix_type, w.c_async_handle_ident)
	g.line(mut b, '${detach}(${c_ctx_var}, (${handle_type}){ .${handle_field} = ${tmp}.${handle_field} });')
}
