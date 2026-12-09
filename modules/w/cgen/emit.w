// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import strings
$import w
$import w.ast
$import w.token
$import w.types

fn (g &Gen) line(b strings.Builder, s string) {
	for _ in 0..g.indent {
		b.write_byte(`\t`)
	}
	b.writeln(s)
}

fn (g &Gen) new_tmp() string {
	g.tmp++
	return '__t${g.tmp}'@(g.allocator)
}

pub fn (g &Gen) infer(id ast.ExprId) types.TypeId {
	ts := g.types_reg
	ct := g.a.expr_type(id)
	if ct > 0 && !ts.is_untyped(ct) && !ts.is_unresolved(ct) && ts.kind_of(ct) != .poly_param {
		return g.resolve_type(ct)
	}
	e := g.a.expr(id)
	match e.kind {
		.ident {
			if lt := g.local_types[e.data.ident.value] {
				if !ts.is_unknown(lt) {
					return g.resolve_type(lt)
				}
			}
			gname := g.global_c_name(e.data.ident.value, e.data.ident.scope_id) or {
				g.mangled_var(e.data.ident.value)
			}
			if gt := g.global_types[gname] {
				if !ts.is_unknown(gt) {
					return g.resolve_type(gt)
				}
			}

			// TODO: is this needed anymore?
			lookup_scope := if e.data.ident.scope_id != '' { e.data.ident.scope_id } else { g.cur_scope }
			if lookup_scope != '' {
				v := g.facts.find_var(e.data.ident.value, lookup_scope)
				if v > 0 && !ts.is_unknown(v) {
					return g.resolve_type(v)
				}
			}
		}
		.basic_lit {
			// A C string literal `c'...'` is a `&char`, not a `string`.
			if e.data.lit.lit_kind == .cstring {
				return ts.with_refs(ts.add_primitive(.char), 1)
			} else if e.data.lit.lit_kind == .integer && e.data.lit.lit_type.is_integer() {
				return ts.add_primitive(e.data.lit.lit_type)
			}
		}
		.array_init {
			if e.data.array_ini.is_fixed {
				return g.fixed_array_type(&e)
			}
		}
		.group {
			return g.infer(e.data.group.left)
		}
		.cast_expr {
			return g.resolve_type(e.data.group.tid)
		}
		.prefix {
			match e.data.prefix.operator.lexeme {
				'*' {
					return ts.unref(g.infer(e.data.prefix.right))
				}
				'&' {
					// `&&ident`, `&&&&ident`, ... N derefs (even depth 2N)
					amp :: g.amp_depth(&e)
					if amp.depth % 2 == 0 {
						t := g.infer(amp.inner)
						for _ in 0..amp.depth / 2 {
							t = ts.unref(t)
						}
						return t
					}
					return ts.ref_up(g.infer(e.data.prefix.right))
				}
				'!' {
					return ts.add_primitive(.bool)
				}
				else {
					return g.infer(e.data.prefix.right)
				}
			}
		}
		.infix {
			if e.data.infix.operator.kind in [8]token.Kind{.eq, .ne, .gt, .lt, .ge, .le, .and, .or} {
				return ts.add_primitive(.bool)
			}
			lt := g.infer(e.data.infix.left)
			if !ts.is_unknown(lt) {
				return ts.combine_arithmetic_type(lt, g.infer(e.data.infix.right))
			}
		}
		.index {
			lt := ts.unwrap_alias(g.infer(e.data.index.left))
			base := ts.with_refs(lt, 0)
			brec :: ts.get(base)
			if brec.kind == .array {
				return g.resolve_type(brec.data.wrap.value_type)
			}
			if brec.kind == .fixed_array {
				return g.resolve_type(brec.data.fa.value_type)
			}
			if brec.kind == .map_type {
				return g.resolve_type(brec.data.mp.value_type)
			}
			if ts.is_voidptr(lt) {
				return ts.add_primitive(.u8)
			}
			if ts.is_ref(lt) {
				return ts.unref(lt)
			}
		}
		.member {
			lt := ts.with_refs(ts.unwrap_alias(g.infer(e.data.ident.left)), 0)
			lrec := ts.get(lt)
			// `.len` on a fixed array is known at compile time
			if e.data.ident.value == 'len' && lrec.kind == .fixed_array {
				return ts.add_primitive(.int)
			}
			if lrec.kind == .struct_type || lrec.kind == .union_type {
				if ts.has_field(lt, e.data.ident.value) {
					return g.resolve_type(ts.field_type(lt, e.data.ident.value))
				}
			}
			left_t := g.infer(e.data.ident.left)
			if key := g.method_key_for(left_t, e.data.ident.value) {
				if fe := g.find_fn_data(key) {
					return ast.fn_expr_type(ts, fe)
				}
			}
			if key := g.method_key_for(ts.unwrap_alias(left_t), e.data.ident.value) {
				if fe := g.find_fn_data(key) {
					return ast.fn_expr_type(ts, fe)
				}
			}
			left := g.a.expr(e.data.ident.left)
			if left.kind == .ident {
				if module_scope := g.module_scope_id(left) {
					obj := g.facts.find_object(e.data.ident.value, module_scope)
					if obj.found() {
						ot := g.resolve_type(g.facts.object_at(obj.si, obj.oi).tid)
						if !ts.is_unknown(ot) {
							return ot
						}
					}
				}
			}
		}
		.call {
			// NOTE: port: W has no option literal, `0` is none here (the host uses a `?types.Type` local)
			rt :types.TypeId= 0
			if !e.data.call.is_spawn {
				t := g.inferrer.infer_type_of_expr(g.a, g.cur_scope, e) or { 0 }
				if t != 0 && !ts.is_unknown(t) {
					rt = t
				}
			}
			if rt == 0 {
				rt = g.call_return_type(&e) or { 0 }
			}
			if rt != 0 {
				resolved := g.resolve_type(rt)
				if e.data.call.propagate != .none || e.data.call.or_block != ast.c_nothing {
					// `call()!` / `call() or {...}`
					return ts.unwrap_option_result(resolved)
				}
				return resolved
			}
		}
		.fn_expr {
			return ast.fn_expr_type(ts, g.a.fn_data(e))
		}
		else {}
	}
	t := g.inferrer.infer_type_of_expr(g.a, g.cur_scope, e) or { ts.tid_unknown() }
	return g.resolve_type(ts.default_type(t))
}

// module_scope_id returns the scope id of the module the identifier `ident` refers to, or `none`.
pub fn (g &Gen) module_scope_id(ident ast.Expr) ?string {
	module_ast :: g.facts.module_ast_of(ident.data.ident.value, ident.data.ident.scope_id) or { return none }
	return module_ast.scope_id
}

pub fn (g &Gen) call_return_type(e &ast.Expr) ?types.TypeId {
	ts := g.types_reg
	if e.data.call.is_spawn {
		// `spawn f()` is a `thread` and not what `f` returns
		if e.data.call.thread_tid == 0 {
			return none
		}
		return g.resolve_type(e.data.call.thread_tid)
	}
	ct := ts.unwrap_alias(g.infer(e.data.call.left))
	crec :: ts.get(ct)
	if crec.kind == .fn_type {
		if crec.data.fnt.return_type != types.c_tid_nothing {
			return g.resolve_type(crec.data.fnt.return_type)
		}
		return none
	}
	callee :: g.a.expr(e.data.call.left)
	key := ''
	if callee.kind == .ident {
		key = g.resolve_fn_key(callee.data.ident.value, callee.data.ident.scope_id) or { return none }
	} else if callee.kind == .member {
		left_t := g.infer(callee.data.ident.left)
		if k := g.method_key_for(left_t, callee.data.ident.value) {
			key = k
		}
		if key == '' {
			if k := g.method_key_for(ts.unwrap_alias(left_t), callee.data.ident.value) {
				key = k
			}
		}
		if key == '' {
			left := g.a.expr(callee.data.ident.left)
			if left.kind == .ident {
				if module_scope := g.module_scope_id(left) {
					mod_cand := '${module_scope}.${callee.data.ident.value}'@(g.allocator)
					if g.fn_keys[mod_cand] {
						key = mod_cand
					}
				}
			}
		}
		if key == '' {
			return none
		}
	} else {
		return none
	}
	fe :: g.find_fn_data(key) or { return none }
	if fe.return_tid == types.c_tid_nothing {
		return none
	}
	return fe.return_tid
}

pub fn (g &Gen) effective_param_type(fd &ast.FnExprData, i int) types.TypeId {
	p :: fd.params[i]
	if fd.foreign_lib != '' || p.is_variadic {
		return p.tid
	}
	return g.promote_ref_param_type(p.tid)
}

// passes_by_ref returns `true` if a parameter of type `t` is passed by reference, a value `array`/`map`.
pub fn (g &Gen) passes_by_ref(t types.TypeId) bool {
	ts := g.types_reg
	rt := g.resolve_type(t)
	base :: ts.get(ts.unwrap_alias(rt))
	return !ts.is_ref(rt) && (base.kind == .map_type || base.kind == .array)
}

pub fn (g &Gen) promote_ref_param_type(t types.TypeId) types.TypeId {
	if g.passes_by_ref(t) {
		return g.types_reg.ref_up(g.resolve_type(t))
	}
	return t
}

pub fn (g &Gen) resolve_fn_key(ident string, scope_id string) ?string {
	if ident !in g.fn_names {
		return none
	}
	n :: int(scope_id.len)
	end := n
	for end > 0 {
		seg_start := end - 1
		for seg_start > 0 && scope_id.at(seg_start - 1) != `.` {
			seg_start--
		}
		if end == n || !w.is_type_scope_ident_at(w.str_view(scope_id, 0, end), seg_start) {
			cand := '${w.str_view(scope_id, 0, end)}.${ident}'
			if g.fn_keys[cand] {
				return cand
			}
			context.@allocator.free(cand.str)
		}
		end = seg_start - 1
	}
	return none
}

pub fn (g &Gen) global_c_name(ident string, scope_id_in string) ?string {
	if ident !in g.global_idents || ident in g.local_types {
		return none
	}
	scope_id := if scope_id_in != '' { scope_id_in } else { g.cur_scope }
	end := int(scope_id.len)
	for end > 0 {
		cand := '${w.str_view(scope_id, 0, end)}.${ident}'
		if name := g.global_c_names[cand] {
			context.@allocator.free(cand.str)
			return name
		}
		context.@allocator.free(cand.str)
		for end > 0 && scope_id.at(end - 1) != `.` {
			end--
		}
		end--
	}
	return none
}

fn (g &Gen) foreign_lib_has_include(lib string) bool {
	for f in g.facts.c_flags {
		if f.kind == .line && f.lib == lib && f.text.trim_space(g.allocator).starts_with('#include') {
			return true
		}
	}
	return false
}

fn (g &Gen) foreign_lib_is_user(lib string, scope_id string) bool {
	v := g.facts.find_var(lib, scope_id)
	if v > 0 {
		rec :: g.types_reg.get(v)
		if rec.kind == .ffi_lib {
			return rec.data.ffi.ffi_user
		}
	}
	return false
}

fn (g &Gen) emit_global_decl(st ast.Stmt) {
	al := g.allocator
	s :: st.data.decl
	g.local_types.clear()
	g.ref_params.clear()
	if s.ident == w.c_ignore_ident {
		return
	}

	g.cur_scope = s.scope_id

	if s.foreign_lib != '' {
		sym :: if s.foreign_symbol != '' { s.foreign_symbol } else { s.ident }
		ct :: if g.types_reg.is_unknown(s.type_hint_tid) { c_ty_i32 } else { g.c_type(s.type_hint_tid) }
		if g.foreign_vars[s.ident].symbol == '' {
			if s.foreign_getter {
				g.foreign_vars[s.ident] = ForeignVar{
					symbol:    sym
					is_getter: true
					ctype:     ct
					lib:       s.foreign_lib
				}
				g.protos.writeln('extern ${ct}* ${sym}(void);')
			} else {
				// NOTE: Bind symbol as private C name aliased to the real symbol
				// This is to avoid `extern` never clashes with a system header declaration (e.g. `stdout`, declared `FILE*` in <stdio.h>)
				cname :: g.mangled_var(s.ident)
				g.foreign_vars[s.ident] = ForeignVar{
					symbol:    cname
					is_getter: false
					ctype:     ct
					lib:       s.foreign_lib
				}
				g.protos.writeln('extern ${ct} ${cname} __asm__(${c_asm_sym}("${sym}"));')
			}
		}
		return
	}

	t := g.decl_type(st)
	if g.types_reg.kind_of(t) == .ffi_lib {
		return
	}
	scoped :: '${s.scope_id}.${s.ident}'@(al)
	name := g.global_c_names[scoped] or { panic('(${@code.file}:${@code.line}) global `${scoped}` has no C name') }
	gkey := 'G:${name}'@(al)
	if g.emitted[gkey] {
		return
	}
	g.emitted[gkey] = true
	if !g.types_reg.is_unknown(t) {
		g.global_types[name] = t
	}
	decl :: g.c_decl(t, name)
	g.globals.writeln('${decl};')
	// Initialise in the program body (should preserve W evaluation order).
	if s.value != ast.c_nothing {
		g.cur_scope = s.scope_id
		g.indent = 1
		val_s :: g.gen_expr(s.value)
		// NOTE: module globals that run code at init (`rand.default_rng` needs `time`'s consts)
		// TODO: fix this somehow
		if g.ai != g.main_ai && !ast.is_simple_init_expr(g.a, s.value) {
			g.flush_pending(g.code_init_b)
			g.line(g.code_init_b, '${name} = ${val_s};')
		} else {
			g.flush_pending(g.init_b)
			g.line(g.init_b, '${name} = ${val_s};')
		}
		g.indent = 0
	}
}

fn (g &Gen) emit_fn(fe ast.Expr) {
	al := g.allocator
	ts := g.types_reg
	f := g.a.fn_data(fe)
	key := ast.fn_scope_id(ts, g.a.fn_data(fe))
	cname := g.unique_fn_c_name(key)
	if f.foreign_lib != '' {
		foreign_sym :: if f.foreign_symbol != '' { f.foreign_symbol } else { f.value }
		if !is_c_ident(foreign_sym) {
			if !g.emitted[cname] {
				g.emitted[cname] = true
				ret := if f.return_tid != types.c_tid_nothing { g.c_type(f.return_tid) } else { c_ty_void }
				ps := strings.new_builder(64, al)
				for i, p in f.params {
					if i > 0 {
						ps.write_string(', ')
					}
					ps.write_string(g.c_type(p.tid))
				}
				pstr := if f.params.len == 0 { c_ty_void } else { ps.clone(al) }
				g.protos.writeln('extern ${ret} ${cname}(${pstr}) __asm__(${c_asm_sym}("${foreign_sym}"));')
			}
			return
		}
		if g.foreign_lib_is_user(f.foreign_lib, f.scope_id) && !g.foreign_lib_has_include(f.foreign_lib) {
			sym :: if f.foreign_symbol != '' { f.foreign_symbol } else { f.value }
			fkey := 'F:${sym}'@(al)
			if !g.emitted[fkey] {
				g.emitted[fkey] = true
				ret := if f.return_tid != types.c_tid_nothing { g.c_type(f.return_tid) } else { c_ty_void }
				ps := strings.new_builder(64, al)
				for i, p in f.params {
					if i > 0 {
						ps.write_string(', ')
					}
					ps.write_string(g.c_type(p.tid))
				}
				pstr := if f.params.len == 0 { c_ty_void } else { ps.clone(al) }
				g.protos.writeln('extern ${ret} ${sym}(${pstr});')
			}
		}
		return
	}
	if g.emitted[cname] {
		return
	}
	g.emitted[cname] = true
	g.local_types.clear()
	g.ref_params.clear()
	ret :: if f.return_tid != types.c_tid_nothing {
		if is_opt_res(ts, f.return_tid) {
			g.result_type_name(ts.unwrap_option_result(f.return_tid))
		} else {
			g.c_type(f.return_tid)
		}
	} else {
		c_ty_void
	}

	// Pass implicit `context` as a pointer to a stack `w_context` as the first param to *all* W functions
	params := strings.new_builder(128, al)
	params.write_string('${c_ty_context}* ${c_ctx_var}')
	for i, p in f.params {
		pt := g.effective_param_type(g.a.fn_data(fe), i)
		params.write_string(', ')
		params.write_string(g.c_decl(pt, g.mangled_var(p.ident)))
		g.local_types[p.ident] = g.resolve_type(p.tid)

		if ts.is_ref(pt) && !ts.is_ref(p.tid) {
			g.ref_params[p.ident] = true
		}
	}
	env_load :: if f.captures.len > 0 { g.closure_env_load(cname) } else { '' }
	g.cur_captures.clear()
	for i, capture in f.captures {
		g.local_types[capture.ident] = g.closure_envs[cname][i]
		g.cur_captures[capture.ident] = capture.by_ref
	}
	pstr :: params.clone(al)
	sig := '${ret} ${cname}(${pstr})'@(al)
	if f.return_tid != types.c_tid_nothing {
		rtr := ts.unwrap_alias(g.resolve_type(f.return_tid))
		if !ts.is_ref(rtr) && ts.kind_of(rtr) == .fn_type {
			sig = g.fnptr_type(rtr, '${cname}(${pstr})'@(al))
		}
	}
	if f.attributes.has(w.c_attr_noreturn) {
		sig = '${c_noreturn} ${sig}'@(al)
	}
	g.protos.writeln('${sig};')
	// NOTE: `inline` only on the definition (C99 6.7.4)
	// NOTE: tcc does not inline/optimize
	def_prefix :: if g.facts.env.prod && f.attributes.has(w.c_attr_inline) { '${c_kw_inline} ' } else { '' }

	// Use `argc`/`argv` if no `@d.__w_args` is defined
	if key == '${w.c_global_ident}.${w.c_arguments_fn_ident}' && f.params.len == 1
		&& !g.facts.env.has_define(w.c_program_args_define) {
		g.emit_runtime_arguments(sig, g.mangled_var(f.params[0].ident))
		return
	}

	saved_ret :: g.cur_ret
	saved_scope :: g.cur_scope
	g.cur_ret = f.return_tid
	g.cur_scope = key
	g.indent = 1
	saved_scopes :: g.declared_scopes
	g.declared_scopes = []#[string]bool{cap: 16, @allocator: al}
	g.push_scope()
	for p in f.params {
		g.mark_declared(g.mangled_var(p.ident))
	}
	for capture in f.captures {
		g.mark_declared(g.mangled_var(capture.ident))
	}
	saved_owns_ctx :: g.owns_ctx
	g.owns_ctx = false
	body_b := strings.new_builder(256, al)
	body :: g.a.stmt(f.body)
	if body.kind == .block {
		for sid in body.data.block.body {
			g.gen_stmt(body_b, sid)
		}
	}
	unused_params := strings.new_builder(64, al)
	for p in f.params {
		if !p.is_used {
			unused_params.write_string('\t(void)${g.mangled_var(p.ident)};\n'@(al))
		}
	}

	if g.cur_ret != types.c_tid_nothing {
		rt := g.cur_ret
		if is_opt_res(ts, rt) {
			inner := g.resolve_type(ts.unwrap_option_result(rt))
			if ts.is_void(inner) {
				g.line(body_b, 'return (${g.result_type_name(inner)}){ .${c_res_state} = ${c_res_state_ok} };')
			}
		}
	}
	g.free_declared_scopes()
	g.declared_scopes = saved_scopes
	g.cur_captures.clear()
	g.indent = 0
	g.cur_ret = saved_ret
	g.cur_scope = saved_scope

	owns_ctx :: g.owns_ctx
	g.owns_ctx = saved_owns_ctx

	if owns_ctx {
		// modify `context`, work on stack copy
		ctx_param := '${c_ty_context}* ${c_ctx_var}'@(al)
		in_param := '${c_ty_context}* ${c_ctx_in_var}'@(al)
		def_sig :: sig.replace(ctx_param, in_param, al)
		g.fns.writeln('${def_prefix}${def_sig} {')
		g.fns.write_string(env_load)
		g.fns.writeln('\t${c_ty_context} ${c_ctx_own_var} = *${c_ctx_in_var};')
		g.fns.writeln('\t${c_ty_context}* ${c_ctx_var} = &${c_ctx_own_var};')
	} else {
		g.fns.writeln('${def_prefix}${sig} {')
		g.fns.write_string(env_load)
	}
	g.fns.writeln('\t(void)${c_ctx_var};')
	g.fns.write_bytes(unused_params)
	g.fns.write_bytes(body_b)
	g.fns.writeln('}')
	if export_attr := f.attributes.get(w.c_attr_export) {
		g.emit_export_wrapper(fe, g.a.expr(export_attr.value).data.lit.value)
	}
	if jni_attr := f.attributes.get(w.c_attr_jni_export) {
		g.emit_export_wrapper(fe, w.jni_export_name(g.a.expr(jni_attr.value).data.lit.value, g.allocator))
	}
}

// emit_export_protos emits the `W_EXPORT` attribute macro and the `context` init prototype of `@[export]`.
fn (g &Gen) emit_export_protos() {
	if g.has_exports {
		return
	}
	g.has_exports = true
	g.protos.writeln('#ifdef _WIN32')
	g.protos.writeln('#define ${c_export_attr} __declspec(dllexport)')
	g.protos.writeln('#else')
	g.protos.writeln('#define ${c_export_attr} __attribute__((used, visibility("default")))')
	g.protos.writeln('#endif')
	g.protos.writeln('void ${c_export_context_init_fn}(${c_ty_context}* ${c_ctx_var});')
}

// emit_export_wrapper emits C function `export_name` wrapper calling the real W function `fe` with a new `context`.
// `context` is freed at the end of the call.
fn (g &Gen) emit_export_wrapper(fe ast.Expr, export_name string) {
	al := g.allocator
	f := g.a.fn_data(fe)
	g.emit_export_protos()
	ret :: if f.return_tid != types.c_tid_nothing { g.c_type(f.return_tid) } else { c_ty_void }
	params := strings.new_builder(64, al)
	args := strings.new_builder(64, al)
	args.write_string(c_ctx_var)
	for i, _ in f.params {
		if i > 0 {
			params.write_string(', ')
		}
		params.write_string(g.c_decl(g.effective_param_type(f, i), '__a${i}'@(al)))
		args.write_string(', __a${i}')
	}
	pstr :: if f.params.len == 0 { c_ty_void } else { params.clone(al) }
	sig :: '${c_export_attr} ${ret} ${export_name}(${pstr})'@(al)
	free_fn :: g.unique_fn_c_name('${w.c_mem_scope_id}.${w.c_mem_free_lazy_arena_fn}'@(al))
	call :: '${g.unique_fn_c_name(ast.fn_scope_id(g.types_reg, f))}(${args.clone(al)})'@(al)
	g.protos.writeln('${sig};')
	g.fns.writeln('${sig} {')
	if g.is_shared {
		g.fns.writeln('\t${c_init_fn}();')
	}
	g.fns.writeln('\t${c_ty_context} ${c_ctx_own_var} = {0};')
	g.fns.writeln('\t${c_ty_context}* ${c_ctx_var} = &${c_ctx_own_var};')
	g.fns.writeln('\t${c_export_context_init_fn}(${c_ctx_var});')
	if ret == c_ty_void {
		g.fns.writeln('\t${call};')
	} else {
		g.fns.writeln('\t${ret} __ret = ${call};')
	}
	for field in [2]string{w.c_temp_allocator_field, w.c_error_allocator_field} {
		g.fns.writeln('\t${free_fn}(${c_ctx_var}, ${c_ctx_own_var}.${c_field(field, al)});')
	}
	if ret != c_ty_void {
		g.fns.writeln('\treturn __ret;')
	}
	g.fns.writeln('}')
}

fn (g &Gen) c_callback(key string, ptr_type string) string {
	al := g.allocator
	fe := g.find_fn_data(key) or { panic('(${@code.file}:${@code.line}) unknown fn "${key}"') }
	f :: fe
	name :: g.unique_fn_c_name(key)
	if f.foreign_lib != '' {
		return '(${ptr_type})(${name})'@(al)
	}
	tramp := '${c_callback_prefix}${name}'@(al)
	saved_ctx :: '${c_callback_prefix}ctx_${name}'@(al)
	if !g.emitted[tramp] {
		g.emitted[tramp] = true
		ret :: if f.return_tid != types.c_tid_nothing { g.c_type(f.return_tid) } else { c_ty_void }
		params := strings.new_builder(64, al)
		args := strings.new_builder(64, al)
		args.write_string('&${c_ctx_own_var}')
		for i, _ in f.params {
			if i > 0 {
				params.write_string(', ')
			}
			params.write_string(g.c_decl(g.effective_param_type(fe, i), '__a${i}'@(al)))
			args.write_string(', __a${i}')
		}
		pstr :: if f.params.len == 0 { c_ty_void } else { params.clone(al) }
		call :: '${name}(${args.clone(al)});'@(al)
		g.globals.writeln('${c_ty_context} ${saved_ctx};')
		g.protos.writeln('${ret} ${tramp}(${pstr});')
		g.fns.writeln('${ret} ${tramp}(${pstr}) {')
		g.fns.writeln('\t${c_ty_context} ${c_ctx_own_var} = ${saved_ctx};')
		if ret == c_ty_void {
			g.fns.writeln('\t${call}')
		} else {
			g.fns.writeln('\treturn ${call}')
		}
		g.fns.writeln('}')
	}
	return '(${saved_ctx} = *${c_ctx_var}, (${ptr_type})${tramp})'@(al)
}

// TODO: this hackery should not be necessary. `arguments` and calls to it should be pure W...
// emit_runtime_arguments emits a C version of `arguments(a)`.
// Building a `[]string` from `argc`/`argv` captured in the generated `main`.
fn (g &Gen) emit_runtime_arguments(sig string, aname string) {
	g.uses_runtime_args = true
	// NOTE: these are declared in globals section (before fn bodies) in `main`...
	g.globals.writeln('${c_ty_i32} __w_prog_argc;')
	g.globals.writeln('${c_ty_u8}** __w_prog_argv;')
	g.fns.writeln('${sig} {')
	// every element is a copy allocated via `a` (or `context.@allocator`), like the W body does
	al := g.allocator
	alloc :: g.unique_fn_c_name('${w.c_mem_scope_id}.${w.c_allocator_ident}.alloc')
	pick :: '(${aname}.${c_field('on_alloc', al)} ? ${aname} : ${c_ctx_var}->${c_field(w.c_allocator_field, al)})'@(al)
	g.fns.writeln('\t${c_ty_string}* __d = (${c_ty_string}*)${alloc}(${c_ctx_var}, ${pick}, sizeof(${c_ty_string}) * (__w_prog_argc > 0 ? __w_prog_argc : 1));')
	g.fns.writeln('\tfor (${c_ty_i32} __i = 0; __i < __w_prog_argc; __i++) {')
	g.fns.writeln('\t\t${c_ty_u32} __n = (${c_ty_u32})strlen((char*)__w_prog_argv[__i]);')
	g.fns.writeln('\t\t${c_ty_u8}* __s = (${c_ty_u8}*)${alloc}(${c_ctx_var}, ${pick}, __n + 1);')
	g.fns.writeln('\t\tmemcpy(__s, __w_prog_argv[__i], __n + 1);')
	g.fns.writeln('\t\t__d[__i] = (${c_ty_string}){ .str = __s, .len = __n };')
	g.fns.writeln('\t}')
	g.fns.writeln('\treturn (${c_ty_array}){ .data = (void*)__d, .len = __w_prog_argc, .cap = __w_prog_argc, .elem_size = sizeof(${c_ty_string}) };')
	g.fns.writeln('}')
}

fn (g &Gen) gen_stmt(b strings.Builder, id ast.StmtId) {
	stmt := g.a.stmt(id)
	match stmt.kind {
		.block {
			if stmt.data.block.is_scoped {
				g.line(b, '{')
				g.indent++
				g.push_scope()
			}
			for sid in stmt.data.block.body {
				g.gen_stmt(b, sid)
			}
			if stmt.data.block.is_scoped {
				g.pop_scope()
				g.indent--
				g.line(b, '}')
			}
		}
		.decl {
			g.gen_decl_stmt(b, stmt)
		}
		.expr_stmt {
			e := g.a.expr(stmt.data.es.expr)
			if e.kind == .if_expr {
				g.gen_if(b, &e, '')
			} else if e.kind == .call && e.data.call.is_spawn {
				g.gen_discarded_spawn(b, &e)
			} else if g.try_discarded_or_call(b, e) {
				// or-block emitted with no temporary
			} else {
				s := g.gen_expr(stmt.data.es.expr)
				g.flush_pending(b)
				if e.kind == .basic_lit || (e.kind != .assign && is_c_value_stmt(s)) {
					g.line(b, '(void)(${s});')
				} else {
					g.line(b, '${s};')
				}
			}
		}
		.return_stmt {
			if g.cur_ret != types.c_tid_nothing {
				if is_opt_res(g.types_reg, g.cur_ret) {
					g.gen_result_return(b, stmt, g.cur_ret)
					return
				}
			}
			if stmt.data.es.expr == ast.c_nothing {
				g.line(b, 'return;')
			} else {
				s :: g.gen_expr_as(stmt.data.es.expr, g.cur_ret)
				g.flush_pending(b)
				g.line(b, 'return ${s};')
			}
		}
		.print_stmt {
			g.gen_print(b, stmt)
		}
		.for_stmt {
			g.gen_for(b, stmt)
		}
		.break_stmt {
			if stmt.data.scoperef.label != '' {
				label :: '${g.loop_labels[stmt.data.scoperef.label]}_break'@(g.allocator)
				g.goto_labels[label] = true
				g.line(b, 'goto ${label};'@(g.allocator))
			} else {
				g.line(b, 'break;')
			}
		}
		.continue_stmt {
			if stmt.data.scoperef.label != '' {
				label :: '${g.loop_labels[stmt.data.scoperef.label]}_continue'@(g.allocator)
				g.goto_labels[label] = true
				g.line(b, 'goto ${label};'@(g.allocator))
			} else {
				g.line(b, 'continue;')
			}
		}
		.assert_stmt {
			// comptime `$if` compile of the program AST, `finalize` rewrites asserts later (`cat/assert.w`)
		}
		.context_push {
			g.owns_ctx = true
			g.line(b, '{ ${c_ty_context} __saved_ctx = *${c_ctx_var};')
			g.indent++
			g.gen_stmt(b, stmt.data.defer.stmt_body)
			g.indent--
			g.line(b, '*${c_ctx_var} = __saved_ctx; }')
		}
		.defer_stmt {
			panic('(${@code.file}:${@code.line}) DeferStmt should have been rewritten by CAT')
		}
		.semicolon, .mark, .error_stmt, .c_block {}
		else {
			g.line(b, '/* TODO stmt: ${int(stmt.kind)} */')
		}
	}
}

pub fn (g &Gen) decl_type(st ast.Stmt) types.TypeId {
	ts := g.types_reg
	s :: st.data.decl
	if !ts.is_unknown(s.type_hint_tid) {
		return g.resolve_type(s.type_hint_tid)
	}
	ti := g.infer(s.value)

	is_bare_void :: ts.is_void(ts.unwrap_alias(ti))
	is_nil :: ts.is_nil(ts.unwrap_alias(ti))
	if !ts.is_unknown(ti) && !is_bare_void && !is_nil && !g.is_bare_collection_struct(ti) {
		return ti
	}
	v := g.facts.find_var(s.ident, s.scope_id)
	if v > 0 {
		rt := g.resolve_type(v)
		if !ts.is_unknown(rt) && ts.kind_of(rt) != .deferred {
			return rt
		}
	}
	return ti
}

fn (g &Gen) is_bare_collection_struct(t types.TypeId) bool {
	base := g.types_reg.with_refs(g.types_reg.unwrap_alias(t), 0)
	rec :: g.types_reg.get(base)
	if rec.kind == .struct_type {
		return rec.data.st.ident == w.c_builtin_array_ident || rec.data.st.ident == w.c_builtin_map_ident
	}
	return false
}

fn (g &Gen) gen_decl_stmt(b strings.Builder, st ast.Stmt) {
	al :: g.allocator
	ts := g.types_reg
	s :: st.data.decl
	if s.foreign_lib != '' {
		return
	}

	val := g.a.expr(s.value)
	if val.kind == .fn_expr && !g.a.fn_data(val).is_anonymous && g.a.fn_data(val).captures.len == 0 {
		return
	}
	if g.try_unwrap_decl(b, st) {
		return
	}
	t := g.decl_type(st)
	if s.ident == w.c_ignore_ident {
		if s.value != ast.c_nothing {
			val_s := g.gen_expr(s.value)
			g.flush_pending(b)
			g.line(b, '(void)(${val_s});')
		}
		return
	}
	name := g.mangled_var(s.ident)
	if !ts.is_unknown(t) {
		g.local_types[s.ident] = t
	}
	already :: g.is_declared(name)
	if s.value == ast.c_nothing {
		if !already {
			g.mark_declared(name)
			g.line(b, '${g.c_decl(t, name)};${unused_var_cast(name, s.is_used, al)}')
		}
		return
	}
	val_s :: g.gen_expr_as(s.value, t)
	g.flush_pending(b)
	if already {
		g.line(b, '${name} = ${val_s};')
	} else {
		g.mark_declared(name)
		g.line(b, '${g.c_decl(t, name)} = ${val_s};${unused_var_cast(name, s.is_used, al)}')
	}
}

// is_exhaustive_enum_match returns `true` if `e` is a `match` on an enum *without* an `else` branch.
pub fn (g &Gen) is_exhaustive_enum_match(e &ast.Expr) bool {
	if e.data.if.match_expr == ast.c_nothing || e.data.if.else_id != ast.c_nothing {
		return false
	}
	ts := g.types_reg
	t := ts.unwrap_alias(g.resolve_type(g.infer(e.data.if.match_expr)))
	return !ts.is_ref(t) && ts.kind_of(t) == .enum_type
}

fn (g &Gen) gen_if(b strings.Builder, e &ast.Expr, assign_to string) {
	// `if x := opt_or_result() { ... } else { ... }` (option/result unwrap).
	if e.data.if.unwrap_ident != '' {
		g.gen_if_unwrap(b, e, assign_to)
		return
	}
	cond_s :: g.gen_expr(e.data.if.cond)
	g.flush_pending(b)
	g.line(b, 'if (${c_cond_text(cond_s, g.allocator)}) {')
	g.indent++
	g.gen_branch_body(b, e.data.if.body, assign_to)
	g.indent--
	nested := 0 // `} else {` levels opened for `else if` conditions with a prelude
	is_enum_match :: g.is_exhaustive_enum_match(e)
	for i, elif in e.data.if.elseif {
		if is_enum_match && i == e.data.if.elseif.len - 1 && elif.prelude.len == 0 {
			g.line(b, '} else {')
		} else if elif.prelude.len > 0 {
			g.line(b, '} else {')
			g.indent++
			for sid in elif.prelude {
				g.gen_stmt(b, sid)
			}
			cond_elif_s :: g.gen_expr(elif.cond)
			g.flush_pending(b)
			g.line(b, 'if (${c_cond_text(cond_elif_s, g.allocator)}) {')
			nested++
		} else {
			g.line(b, '} else if (${c_cond_text(g.gen_expr(elif.cond), g.allocator)}) {')
		}
		g.indent++
		g.gen_branch_body(b, elif.body, assign_to)
		g.indent--
	}
	if e.data.if.else_id != ast.c_nothing {
		g.line(b, '} else {')
		g.indent++
		g.gen_branch_body(b, e.data.if.else_id, assign_to)
		g.indent--
	}
	g.line(b, '}')
	for _ in 0..nested {
		g.indent--
		g.line(b, '}')
	}
}

// gen_branch_body emits a branch block. When `assign_to` is set, the branch's trailing
// expression value is assigned to it (if-expression form).
fn (g &Gen) gen_branch_body(b strings.Builder, body_id ast.StmtId, assign_to string) {
	g.push_scope()
	defer {
		g.pop_scope()
	}
	body :: g.a.stmt(body_id)
	if assign_to == '' {
		g.gen_stmt(b, body_id)
		return
	}
	if body.kind == .block {
		for i, sid in body.data.block.body {
			last :: i == body.data.block.body.len - 1
			st := g.a.stmt(sid)
			// A trailing call to "no return" / void (e.g. `panic(...)`/`exit(...)`)
			if last && st.kind == .expr_stmt && !g.is_call_to_no_return(st.data.es.expr) {
				// branch of `gen_if_ref` gives the address of its value
				ra :: if g.ref_assigns.len > 0 { g.ref_assigns[assign_to] or { RefAssign{} } } else { RefAssign{} }
				s :: if ra.tid > 0 { g.gen_branch_ref(st.data.es.expr, body_id, ra) } else { g.gen_expr(st.data.es.expr) }
				g.flush_pending(b)
				g.line(b, '${assign_to} = ${s};')
			} else {
				g.gen_stmt(b, sid)
			}
		}
	}
}

// is_call_to_no_return returns `true` if `id` is a call to a resolved function with no return / void (e.g. `panic(...)`/`exit(...)`)
pub fn (g &Gen) is_call_to_no_return(id ast.ExprId) bool {
	ts := g.types_reg
	e :: g.a.expr(id)
	if e.kind != .call {
		return false
	}
	ct := ts.unwrap_alias(g.infer(e.data.call.left))
	crec :: ts.get(ct)
	if crec.kind == .fn_type {
		return crec.data.fnt.return_type == types.c_tid_nothing
	}
	callee :: g.a.expr(e.data.call.left)
	if callee.kind == .ident {
		key := g.resolve_fn_key(callee.data.ident.value, callee.data.ident.scope_id) or { return false }
		fe :: g.find_fn_data(key) or { return false }
		return fe.return_tid == types.c_tid_nothing
	}
	return false
}

fn (g &Gen) gen_if_unwrap(b strings.Builder, e &ast.Expr, assign_to string) {
	ts := g.types_reg
	cond := g.a.expr(e.data.if.cond)
	inner := if cond.kind == .call {
		crt := g.call_return_type(&cond) or { ts.tid_unknown() }
		ts.unwrap_option_result(crt)
	} else {
		ts.unwrap_option_result(g.infer(e.data.if.cond))
	}
	res :: g.result_type_name(inner)
	tmp_name :: g.new_tmp()
	cond_c :: if cond.kind == .call { g.gen_call_raw(&cond) } else { g.gen_expr(e.data.if.cond) }
	g.line(b, '${res} ${tmp_name} = ${cond_c};')
	g.line(b, 'if (${tmp_name}.${c_res_state} == ${c_res_state_ok}) {')
	g.indent++
	if e.data.if.unwrap_ident != '_' {
		g.local_types[e.data.if.unwrap_ident] = inner
		g.line(b, '${g.c_decl(inner, g.mangled_var(e.data.if.unwrap_ident))} = ${tmp_name}.${c_res_val};')
	}
	g.gen_branch_body(b, e.data.if.body, assign_to)
	g.indent--
	if e.data.if.else_id != ast.c_nothing {
		g.line(b, '} else {')
		g.indent++
		g.gen_branch_body(b, e.data.if.else_id, assign_to)
		g.indent--
	}
	g.line(b, '}')
}

// inline_stmt writes a `for` init statement (decl/expr) without a trailing `;` or newline.
fn (g &Gen) inline_stmt(id ast.StmtId) string {
	st := g.a.stmt(id)
	match st.kind {
		.decl {
			t := g.decl_type(st)
			if !g.types_reg.is_unknown(t) {
				g.local_types[st.data.decl.ident] = t
			}
			name := g.mangled_var(st.data.decl.ident)
			if st.data.decl.value == ast.c_nothing {
				return g.c_decl(t, name)
			}
			return '${g.c_decl(t, name)} = ${g.gen_expr(st.data.decl.value)}'@(g.allocator)
		}
		.expr_stmt {
			return g.gen_expr(st.data.es.expr)
		}
		else {
			return ''
		}
	}
}

fn (g &Gen) gen_for(b strings.Builder, st ast.Stmt) {
	s :: st.data.for
	if s.label == '' {
		g.gen_for_loop(b, st, '')
		return
	}
	// `<label>: for` (`goto` labels around the loop)
	prev :: g.loop_labels[s.label] or { '' }
	c_label := '${g.new_tmp()}_${s.label}'@(g.allocator)
	g.loop_labels[s.label] = c_label
	g.gen_for_loop(b, st, c_label)
	break_label :: '${c_label}_break'@(g.allocator)
	if g.goto_labels[break_label] {
		g.line(b, '${break_label}: ;'@(g.allocator))
	}
	if prev == '' {
		g.loop_labels.delete(s.label)
	} else {
		g.loop_labels[s.label] = prev
	}
}

fn (g &Gen) gen_for_loop(b strings.Builder, st ast.Stmt, c_label string) {
	s := st.data.for
	match s.style {
		.while {
			cond :: g.gen_loop_cond(s.cond, 'true')
			if s.prelude.len > 0 || g.pending.len > 0 {
				g.line(b, 'for (;;) {')
				g.indent++
				g.gen_for_prelude_and_cond(b, s, cond)
			} else {
				g.line(b, 'while (${c_cond_text(cond, g.allocator)}) {')
				g.indent++
			}
			g.gen_for_body(b, s.stmt_body, c_label)
			g.indent--
			g.line(b, '}')
		}
		.for {
			init_s :: if s.init == ast.c_nothing { '' } else { g.inline_stmt(s.init) }
			incr_s :: if s.incr == ast.c_nothing { '' } else { g.gen_expr(s.incr) }
			cond_s :: g.gen_loop_cond(s.cond, '')
			if s.prelude.len > 0 || g.pending.len > 0 {
				// NOTE: increment should stay in loop header so `continue` works
				g.line(b, 'for (${init_s}; ; ${incr_s}) {')
				g.indent++
				g.gen_for_prelude_and_cond(b, s, cond_s)
			} else {
				g.line(b, 'for (${init_s}; ${c_cond_text(cond_s, g.allocator)}; ${incr_s}) {')
				g.indent++
			}
			g.gen_for_body(b, s.stmt_body, c_label)
			g.indent--
			g.line(b, '}')
		}
		.for_in_range {
			ident :: if s.ident == w.c_ignore_ident {
				g.new_tmp()
			} else {
				g.mangled_var(s.ident)
			}
			start_t := g.infer(s.cond)
			ct :: g.c_type(start_t)
			if s.ident != w.c_ignore_ident {
				g.local_types[s.ident] = start_t
			}
			if s.prelude.len > 0 {
				g.line(b, 'for (${ct} ${ident} = ${g.gen_expr(s.cond)}; ; ${ident}++) {')
				g.indent++
				g.gen_for_prelude_and_cond(b, s, '${ident} < ${g.gen_expr(s.incr)}'@(g.allocator))
			} else {
				g.line(b, 'for (${ct} ${ident} = ${g.gen_expr(s.cond)}; ${ident} < ${g.gen_expr(s.incr)}; ${ident}++) {')
				g.indent++
			}
			g.gen_for_body(b, s.stmt_body, c_label)
			g.indent--
			g.line(b, '}')
		}
		.for_in_array {
			g.line(b, '/* TODO for_in_array (should be desugared) */')
		}
	}
}

fn (g &Gen) gen_loop_cond(cond ast.ExprId, default string) string {
	if cond == ast.c_nothing {
		return default
	}
	g.indent++
	text := g.gen_expr(cond)
	g.indent--
	return text
}

fn (g &Gen) gen_for_prelude_and_cond(b strings.Builder, s ast.ForData, cond string) {
	for sid in s.prelude {
		g.gen_stmt(b, sid)
	}
	if cond != '' {
		g.flush_pending(b)
		g.line(b, 'if (!(${cond})) { break; }')
	}
}

fn (g &Gen) gen_for_body(b strings.Builder, body_id ast.StmtId, c_label string) {
	g.push_scope()
	defer {
		g.pop_scope()
	}
	body :: g.a.stmt(body_id)
	if body.kind == .block {
		for sid in body.data.block.body {
			g.gen_stmt(b, sid)
		}
	} else {
		g.gen_stmt(b, body_id)
	}
	continue_label :: '${c_label}_continue'@(g.allocator)
	if c_label != '' && g.goto_labels[continue_label] {
		g.flush_pending(b)
		g.line(b, '${continue_label}: ;'@(g.allocator))
	}
}

// is_c_ident returns `true` if `name` is a valid C identifier.
fn is_c_ident(name string) bool {
	if name.len == 0 || name[0].is_digit() {
		return false
	}
	for ch in name {
		if !ch.is_letter() && !ch.is_digit() && ch != `_` {
			return false
		}
	}
	return true
}
