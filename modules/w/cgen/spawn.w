// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import strings
$import w
$import w.ast
$import w.types

struct SpawnTarget {
	c_name       string // C function to call
	fn_type      types.TypeId
	param_types  []string // C types of arguments (in call order)
	param_wtypes []types.TypeId // declared W types of the parameters, `c_tid_nothing` for an argument without one
	by_ref       []bool // the parameter is a value `array`/`map` passed by reference
	ret_type     string // C type of value the call returns (`void` = none)
	fn_key       string // W fn key behind `c_name`
}

fn (g &Gen) gen_spawn(e ast.Expr) string {
	al := g.allocator
	ts := g.types_reg
	thread_type := e.data.call.thread_tid
	if thread_type == 0 {
		return '0 /* spawn without a resolved thread type */'
	}

	thread_c := g.c_type(thread_type)
	is_void := ts.bare_ident(ts.with_refs(thread_type, 0)) == w.c_async_void_thread_ident

	target := g.spawn_target(e) or { return '0 /* spawn of an unsupported call */' }

	id := g.new_tmp()
	arg_struct := 'w_spawn_arg${id}'@(al)
	wrapper := 'w_spawn_wrap${id}'@(al)
	by_value := target.c_name == ''

	// argument struct
	tb := strings.new_builder(256, al)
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
	g.types_b.write_bytes(tb)

	// wrapper
	call_args := strings.new_builder(64, al)
	call_args.write_string(c_ctx_var)
	for i, _ in target.param_types {
		call_args.write_string(if target.by_ref[i] { ', &a->a${i}' } else { ', a->a${i}' })
	}
	callee := if by_value { 'a->fn' } else { target.c_name }
	fb := strings.new_builder(256, al)
	g.protos.writeln('static void* ${wrapper}(void* p);')
	fb.writeln('static void* ${wrapper}(void* p) {')
	fb.writeln('\t${arg_struct}* a = (${arg_struct}*)p;')
	fb.writeln('\t${c_ty_context} ${c_ctx_own_var} = *a->ctx;')
	fb.writeln('\t${c_ty_context}* ${c_ctx_var} = &${c_ctx_own_var};')
	fb.writeln('\t(void)${c_ctx_var};')
	// NOTE: like passed `context`s, threads get their own temp/error arenas (shared ones are not thread safe)
	arena_fn := g.unique_fn_c_name('${w.c_mem_scope_id}.${w.c_mem_thread_arena_fn}'@(al))
	arena_end_fn := g.unique_fn_c_name('${w.c_mem_scope_id}.${w.c_mem_thread_arena_end_fn}'@(al))
	arenas := [2]string{
		'${c_ctx_own_var}.${c_field(w.c_temp_allocator_field, al)}'@(al),
		'${c_ctx_own_var}.${c_field(w.c_error_allocator_field, al)}'@(al),
	}
	for arena in arenas {
		fb.writeln('\t${arena} = ${arena_fn}(${c_ctx_var}, ${arena});')
	}
	fb.writeln('\tatomic_store_explicit(a->ready, 1, memory_order_release);')
	cargs := call_args.clone(al)
	if is_void {
		fb.writeln('\t${callee}(${cargs});')
	} else {
		fb.writeln('\t*(a->ret) = ${callee}(${cargs});')
	}
	for arena in arenas {
		fb.writeln('\t${arena_end_fn}(${c_ctx_var}, ${arena});')
	}
	fb.writeln('\tfree(a);')
	fb.writeln('\treturn (void*)0;')
	fb.writeln('}')
	g.fns.write_bytes(fb)

	ctx_var := '${id}_arg'@(al)
	ready_var := '${id}_ready'@(al)
	ret_var := '${id}_ret'@(al)
	handle_var := '${id}_h'@(al)
	pb := strings.new_builder(256, al)
	g.line(pb, '${arg_struct}* ${ctx_var} = (${arg_struct}*)malloc(sizeof(${arg_struct}));')
	g.line(pb, 'atomic_int ${ready_var} = 0;')
	g.line(pb, '${ctx_var}->ctx = ${c_ctx_var};')
	g.line(pb, '${ctx_var}->ready = &${ready_var};')
	if by_value {
		g.line(pb, '${ctx_var}->fn = ${g.gen_expr(e.data.call.left)};')
	}
	for i, arg in e.data.call.exprs {
		g.line(pb, '${ctx_var}->a${i} = ${g.spawn_arg(target, i, arg)};')
	}
	if !is_void {
		g.line(pb, '${target.ret_type}* ${ret_var} = (${target.ret_type}*)malloc(sizeof(${target.ret_type}));')
		g.line(pb, '${ctx_var}->ret = ${ret_var};')
	}
	start := g.unique_fn_c_name('${w.c_async_scope_id}.${w.c_async_thread_start_fn}')
	handle_type := mangle(c_prefix_type, w.c_async_handle_ident, al)
	g.line(pb, '${handle_type} ${handle_var}_raw = ${start}(${c_ctx_var}, (void*)${wrapper}, (void*)${ctx_var});')
	g.line(pb, 'uintptr_t ${handle_var} = ${handle_var}_raw.${c_field(w.c_async_thread_handle_field, al)};')

	g.line(pb, 'if (${handle_var} != 0) {')
	g.line(pb, '\twhile (!atomic_load_explicit(&${ready_var}, memory_order_acquire)) {')
	yield_fn := g.unique_fn_c_name('${w.c_async_scope_id}.${w.c_async_yield_fn}')
	g.line(pb, '\t\t${yield_fn}(${c_ctx_var});')
	g.line(pb, '\t}')
	g.line(pb, '}')
	g.pending.write_bytes(pb)

	handle_field := c_field(w.c_async_thread_handle_field, al)
	if is_void {
		return '((${thread_c}){ .${handle_field} = ${handle_var} })'@(al)
	}
	result_field := c_field(w.c_async_thread_result_field, al)
	return '((${thread_c}){ .${handle_field} = ${handle_var}, .${result_field} = ${ret_var} })'@(al)
}

fn (g &Gen) spawn_target(e ast.Expr) ?SpawnTarget {
	al := g.allocator
	ts := g.types_reg
	n := e.data.call.exprs.len
	wtypes := []types.TypeId{cap: n, @allocator: al}
	by_ref := []bool{cap: n, @allocator: al}
	c_name := ''
	fn_type := types.c_tid_nothing
	ret_type := c_ty_void
	key := g.spawn_callee_key(e)
	if key != '' {
		fe := g.find_fn(key) or { return none }
		c_name = g.unique_fn_c_name(key)
		if fe.data.fn_.return_tid != types.c_tid_nothing {
			ret_type = g.c_type(fe.data.fn_.return_tid)
		}
		for i, _ in e.data.call.exprs {
			if i >= fe.data.fn_.params.len {
				wtypes << types.c_tid_nothing
				by_ref << false
				continue
			}
			p := fe.data.fn_.params[i]
			wtypes << p.tid
			// NOTE: foreign fns and variadics take the type as declared
			by_ref << (fe.data.fn_.foreign_lib == '' && !p.is_variadic && g.passes_by_ref(p.tid))
		}
	} else {
		ft := ts.unwrap_alias(g.resolve_type(g.infer(e.data.call.left)))
		frec := ts.get(ft)
		if frec.kind != .fn_type {
			return none
		}
		fn_type = ft
		if frec.data.fnt.return_type != types.c_tid_nothing {
			ret_type = g.c_type(frec.data.fnt.return_type)
		}
		for i, _ in e.data.call.exprs {
			if i >= frec.data.fnt.params.len || frec.data.fnt.params[i].is_variadic {
				wtypes << types.c_tid_nothing
				by_ref << false
				continue
			}
			wtypes << frec.data.fnt.params[i].tid
			by_ref << g.passes_by_ref(frec.data.fnt.params[i].tid)
		}
	}
	param_types := []string{cap: n, @allocator: al}
	for _, t in wtypes {
		param_types << if t == types.c_tid_nothing { '${c_ty_void}*'@(al) } else { g.c_type(t) }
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

fn (g &Gen) spawn_callee_key(e ast.Expr) string {
	callee := g.a.expr(e.data.call.left)
	if callee.kind == .ident {
		return g.resolve_fn_key(callee.data.ident.value, callee.data.ident.scope_id) or { '' }
	}
	if callee.kind == .member {
		return g.member_call_key(e.data.call.left, callee) or { '' }
	}
	return ''
}

// spawn_arg returns the C value of argument `i` as the thread's argument struct holds it.
fn (g &Gen) spawn_arg(target SpawnTarget, i int, arg ast.ExprId) string {
	t := target.param_wtypes[i]
	if t == types.c_tid_nothing {
		return g.gen_expr(arg)
	}
	return g.coerce_arg(arg, t)
}

fn (g &Gen) gen_discarded_spawn(b &strings.Builder, e ast.Expr) {
	al := g.allocator
	s := g.gen_spawn(e)
	g.flush_pending(b)
	tmp_name := g.new_tmp()
	thread_type := e.data.call.thread_tid
	if thread_type == 0 {
		g.line(b, '${s};')
		return
	}

	g.line(b, '${g.c_type(thread_type)} ${tmp_name} = ${s};')
	detach := g.unique_fn_c_name('${w.c_async_scope_id}.${w.c_async_thread_detach_fn}')
	handle_field := c_field(w.c_async_thread_handle_field, al)
	handle_type := mangle(c_prefix_type, w.c_async_handle_ident, al)
	g.line(b, '${detach}(${c_ctx_var}, (${handle_type}){ .${handle_field} = ${tmp_name}.${handle_field} });')
}
