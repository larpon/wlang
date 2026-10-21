// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cgen

import strings
import w
import w.ast
import w.types
import w.facts as _ { ScopeKey }

fn (mut g Gen) line(mut b strings.Builder, s string) {
	for _ in 0 .. g.indent {
		b.write_string('\t')
	}
	b.writeln(s)
}

fn (mut g Gen) new_tmp() string {
	g.tmp++
	return '__t${g.tmp}'
}

fn (mut g Gen) infer(id ast.ExprId) types.Type {
	e := g.a.expr(id)
	match e {
		ast.IdentExpr {
			if lt := g.local_types[e.value] {
				if !lt.is_unknown() {
					return g.resolve_type(lt)
				}
			}
			gname := g.global_c_name(e.value, e.scope_id) or { mangle(c_prefix_var, e.value) }
			if gt := g.global_types[gname] {
				if !gt.is_unknown() {
					return g.resolve_type(gt)
				}
			}

			// TODO: is this needed anymore?
			lookup_scope := if e.scope_id != '' { e.scope_id } else { g.cur_scope }
			if lookup_scope != '' {
				v_opt, _ := g.facts.find_var(e.value, ScopeKey.from_id(lookup_scope))
				if v := v_opt {
					if !v.type.is_unknown() {
						return g.resolve_type(v.type)
					}
				}
			}
		}
		ast.BasicLitExpr {
			// A C string literal `c'...'` is a `&char`, not a `string`.
			if e.kind == .cstring {
				return types.Type(types.Primitive{
					type: .char
					refs: 1
				})
			} else if e.kind == .integer && w.is_integer_kind(e.type) && !w.is_untyped_kind(e.type) {
				return types.Type(types.primitive(e.type))
			}
		}
		ast.ArrayInitExpr {
			if e.is_fixed {
				return types.Type(g.fixed_array_type(e))
			}
		}
		ast.GroupExpr {
			return g.infer(e.expr)
		}
		ast.CastExpr {
			return g.resolve_type(e.type)
		}
		ast.PrefixExpr {
			match e.operator.lexeme {
				'*' {
					return g.infer(e.right).unref()
				}
				'&' {
					// `&&ident`, `&&&&ident`, ... N derefs (even depth 2N)
					depth, inner_id := g.amp_depth(e)
					if depth % 2 == 0 {
						mut t := g.infer(inner_id)
						for _ in 0 .. depth / 2 {
							t = t.unref()
						}
						return t
					}
					return g.infer(e.right).ref()
				}
				'!' {
					return types.Type(types.primitive(.bool))
				}
				else {
					return g.infer(e.right)
				}
			}
		}
		ast.InfixExpr {
			if e.operator.kind in [.eq, .ne, .gt, .lt, .ge, .le, .and, .or]! {
				return types.Type(types.primitive(.bool))
			}
			lt := g.infer(e.left)
			if !lt.is_unknown() {
				return types.combine_arithmetic_types(lt, g.infer(e.right))
			}
		}
		ast.IndexExpr {
			lt := g.infer(e.left).unwrap_alias()
			base := lt.with_refs(0)
			if base is types.Array {
				return g.resolve_type(base.value_type)
			}
			if base is types.FixedArray {
				return g.resolve_type(base.value_type)
			}
			if base is types.Map {
				return g.resolve_type(base.value_type)
			}
			if lt.is_voidptr() {
				return types.Type(types.primitive(.u8))
			}
			if lt.is_ref() {
				return lt.unref()
			}
		}
		ast.MemberExpr {
			lt := g.infer(e.left).unwrap_alias().with_refs(0)
			// `.len` on a fixed array is known at compile time
			if e.ident == 'len' && lt is types.FixedArray {
				return types.Type(types.primitive(.int))
			}
			if lt is types.Struct {
				if lt.has_field(e.ident) {
					return g.resolve_type(lt.get_field_type(e.ident))
				}
			} else if lt is types.Union {
				if lt.has_field(e.ident) {
					return g.resolve_type(lt.get_field_type(e.ident))
				}
			}
			left_t := g.infer(e.left)
			if key := g.method_key_for(left_t, e.ident) {
				if fe := g.find_fn(key) {
					return types.Type(fe.type())
				}
			}
			if key := g.method_key_for(left_t.unwrap_alias(), e.ident) {
				if fe := g.find_fn(key) {
					return types.Type(fe.type())
				}
			}
			left := g.a.expr(e.left)
			if left is ast.IdentExpr {
				if module_ast := g.facts.module_ast_of(left.value, ScopeKey.from_id(left.scope_id)) {
					obj, _ := g.facts.find_object(e.ident, ScopeKey.from_id(module_ast.scope_id))
					if o := obj {
						ot := g.resolve_type(o.type())
						if !ot.is_unknown() {
							return ot
						}
					}
				}
			}
		}
		ast.CallExpr {
			mut rt_opt := ?types.Type(none)
			if !e.is_spawn {
				if t := g.infer.infer_type_from_expr(g.a, ScopeKey.from_id(g.cur_scope),
					e)
				{
					if !t.is_unknown() {
						rt_opt = t
					}
				}
			}
			if rt_opt == none {
				rt_opt = g.call_return_type(e)
			}
			if rt := rt_opt {
				resolved := g.resolve_type(rt)
				if e.propagate || e.or_block != ast.c_nothing {
					// `call()!` / `call() or {...}`
					return resolved.unwrap_option_result()
				}
				return resolved
			}
		}
		ast.FnExpr {
			return types.Type(e.type())
		}
		else {}
	}
	mut t := g.infer.infer_type_from_expr(g.a, ScopeKey.from_id(g.cur_scope), e) or {
		types.c_type_unknown
	}
	return g.resolve_type(t.default_type())
}

fn (mut g Gen) call_return_type(e ast.CallExpr) ?types.Type {
	if e.is_spawn {
		// `spawn f()` is a `thread` and not what `f` returns
		return g.resolve_type(e.thread_type.get()?)
	}
	ct := g.infer(e.callee).unwrap_alias()
	if ct is types.FnType {
		if rt := ct.return_type.get() {
			return g.resolve_type(rt)
		}
		return none
	}
	callee := g.a.expr(e.callee)
	mut key := ''
	if callee is ast.IdentExpr {
		key = g.resolve_fn_key(callee.value, callee.scope_id) or { return none }
	} else if callee is ast.MemberExpr {
		left_t := g.infer(callee.left)
		if k := g.method_key_for(left_t, callee.ident) {
			key = k
		}
		if key == '' {
			if k := g.method_key_for(left_t.unwrap_alias(), callee.ident) {
				key = k
			}
		}
		if key == '' {
			left := g.a.expr(callee.left)
			if left is ast.IdentExpr {
				mod_cand := 'global.${left.value}.${callee.ident}'
				if g.fn_keys[mod_cand] {
					key = mod_cand
				}
			}
		}
		if key == '' {
			return none
		}
	} else {
		return none
	}
	fe := g.find_fn(key) or { return none }
	return fe.return_type.get()
}

fn (g &Gen) effective_param_type(fe ast.FnExpr, i int) types.Type {
	p := fe.params[i]
	if fe.foreign.present || p.is_variadic {
		return p.type
	}
	return g.promote_ref_param_type(p.type)
}

// passes_by_ref returns `true` if a parameter of type `t` is passed by reference, a value `array`/`map`.
fn (g &Gen) passes_by_ref(t types.Type) bool {
	rt := g.resolve_type(t)
	base := rt.unwrap_alias()
	return !rt.is_ref() && (base is types.Map || base is types.Array)
}

// promote_ref_param_type returns `t` as a reference if `t` is a value `array`/`map`.
fn (g &Gen) promote_ref_param_type(t types.Type) types.Type {
	if g.passes_by_ref(t) {
		return g.resolve_type(t).ref()
	}
	return t
}

fn (g &Gen) resolve_fn_key(ident string, scope_id string) ?string {
	parts := scope_id.split('.')
	for i := parts.len; i >= 1; i-- {
		if i < parts.len && w.is_type_scope_ident(parts[i - 1]) {
			continue
		}
		cand := '${parts[..i].join('.')}.${ident}'
		if g.fn_keys[cand] {
			return cand
		}
	}
	return none
}

// global_c_name returns the C name of the global `ident` seen from `scope_id`.
fn (g &Gen) global_c_name(ident string, scope_id string) ?string {
	if ident in g.local_types {
		return none
	}
	parts := if scope_id != '' { scope_id } else { g.cur_scope }.split('.')
	for i := parts.len; i >= 1; i-- {
		if name := g.global_c_names['${parts[..i].join('.')}.${ident}'] {
			return name
		}
	}
	return none
}

fn (g &Gen) foreign_lib_has_include(lib string) bool {
	for f in g.facts.c_flags {
		if f.kind == .line && f.lib == lib && f.text.trim_space().starts_with('#include') {
			return true
		}
	}
	return false
}

fn (g &Gen) foreign_lib_is_user(lib string, scope_id string) bool {
	v, _ := g.facts.find_var(lib, ScopeKey.from_id(scope_id))
	if vv := v {
		t := vv.type
		if t is types.FFILib {
			return t.type == .user
		}
	}
	return false
}

fn (mut g Gen) emit_global_decl(s ast.DeclStmt) {
	g.local_types = map[string]types.Type{}
	g.ref_params = map[string]bool{}
	if s.ident == w.c_ignore_ident {
		return
	}

	g.cur_scope = s.scope_id

	if foreign := s.foreign.get() {
		sym := if foreign.symbol != '' { foreign.symbol } else { s.ident }
		mut ct := if s.type_hint.is_unknown() { c_ty_i32 } else { g.c_type(s.type_hint) }
		if g.foreign_vars[s.ident].symbol == '' {
			if foreign.is_getter {
				g.foreign_vars[s.ident] = ForeignVar{
					symbol:    sym
					is_getter: true
					ctype:     ct
					lib:       foreign.lib
				}
				g.protos.writeln('extern ${ct}* ${sym}(void);')
			} else {
				// NOTE: Bind symbol as private C name aliased to the real symbol
				// This is to avoid `extern` never clashes with a system header declaration (e.g. `stdout`, declared `FILE*` in <stdio.h>)
				cname := mangle(c_prefix_var, s.ident)
				g.foreign_vars[s.ident] = ForeignVar{
					symbol:    cname
					is_getter: false
					ctype:     ct
					lib:       foreign.lib
				}
				g.protos.writeln('extern ${ct} ${cname} __asm__("${sym}");')
			}
		}
		return
	}

	t := g.decl_type(s)
	if t is types.FFILib {
		return
	}
	name := g.global_c_names['${s.scope_id}.${s.ident}'] or {
		panic('(${@FILE_LINE}) global `${s.scope_id}.${s.ident}` has no C name')
	}
	if g.emitted['G:${name}'] {
		return
	}
	g.emitted['G:${name}'] = true
	if !t.is_unknown() {
		g.global_types[name] = t
	}
	g.globals.writeln('${g.c_decl(t, name)};')
	// Initialise in the program body (should preserve W evaluation order).
	if s.value != ast.c_nothing {
		g.cur_scope = s.scope_id
		g.indent = 1
		val_s := g.gen_expr(s.value)
		// NOTE: module globals that run code at init (`rand.default_rng` needs `time`'s consts)
		// TODO: fix this somehow
		if g.a != g.main_ast && !ast.is_simple_init_expr(g.a, s.value) {
			g.flush_pending(mut g.code_init_b)
			g.line(mut g.code_init_b, '${name} = ${val_s};')
		} else {
			g.flush_pending(mut g.init_b)
			g.line(mut g.init_b, '${name} = ${val_s};')
		}
		g.indent = 0
	}
}

fn (mut g Gen) emit_fn(fe ast.FnExpr) {
	key := fe.scope_id()
	cname := g.unique_fn_c_name(key)
	if foreign := fe.foreign.get() {
		if g.foreign_lib_is_user(foreign.lib, fe.scope_id)
			&& !g.foreign_lib_has_include(foreign.lib) {
			sym := if foreign.symbol != '' { foreign.symbol } else { fe.ident }
			if !g.emitted['F:${sym}'] {
				g.emitted['F:${sym}'] = true
				ret := if rt := fe.return_type.get() { g.c_type(rt) } else { c_ty_void }
				mut ps := []string{}
				for p in fe.params {
					ps << g.c_type(p.type)
				}
				pstr := if ps.len == 0 { c_ty_void } else { ps.join(', ') }
				g.protos.writeln('extern ${ret} ${sym}(${pstr});')
			}
		}
		return
	}
	if g.emitted[cname] {
		return
	}
	g.emitted[cname] = true
	g.local_types = map[string]types.Type{}
	g.ref_params = map[string]bool{}
	ret := if rt := fe.return_type.get() {
		if is_opt_res(rt) { g.result_type_name(rt.unwrap_option_result()) } else { g.c_type(rt) }
	} else {
		c_ty_void
	}
	// Pass implicit `context` as a pointer to a stack `w_context` as the first param to *all* W functions
	mut params := ['${c_ty_context}* ${c_ctx_var}']
	for i, p in fe.params {
		pt := g.effective_param_type(fe, i)
		params << g.c_decl(pt, mangle(c_prefix_var, p.ident))
		g.local_types[p.ident] = g.resolve_type(p.type)

		if pt.is_ref() && !p.type.is_ref() {
			g.ref_params[p.ident] = true
		}
	}
	pstr := params.join(', ')
	mut sig := '${ret} ${cname}(${pstr})'
	if rt := fe.return_type.get() {
		rtr := g.resolve_type(rt).unwrap_alias()
		if !rtr.is_ref() && rtr is types.FnType {
			sig = g.fnptr_type(rtr, '${cname}(${pstr})')
		}
	}
	g.protos.writeln('${sig};')

	// Use `argc`/`argv` if no `@d.__w_args` is defined
	if key == '${w.c_global_ident}.${w.c_arguments_fn_ident}' && fe.params.len == 1
		&& !g.facts.env.has_define(w.c_program_args_define) {
		g.emit_runtime_arguments(sig, mangle(c_prefix_var, fe.params[0].ident))
		return
	}

	saved_ret := g.cur_ret
	saved_scope := g.cur_scope
	g.cur_ret = fe.return_type.get()
	g.cur_scope = key
	g.indent = 1
	saved_scopes := g.declared_scopes
	g.declared_scopes = [map[string]bool{}]
	for p in fe.params {
		g.mark_declared(mangle(c_prefix_var, p.ident))
	}
	saved_owns_ctx := g.owns_ctx
	g.owns_ctx = false
	mut body_b := strings.new_builder(256)
	body := g.a.stmt(fe.body)
	if body is ast.BlockStmt {
		for sid in body.body {
			g.gen_stmt(mut body_b, sid)
		}
	}

	if rt := g.cur_ret {
		if is_opt_res(rt) {
			inner := g.resolve_type(rt.unwrap_option_result())
			if inner.is_void() {
				g.line(mut body_b, 'return (${g.result_type_name(inner)}){ .${c_res_state} = ${c_res_state_ok} };')
			}
		}
	}
	g.declared_scopes = saved_scopes
	g.indent = 0
	g.cur_ret = saved_ret
	g.cur_scope = saved_scope

	owns_ctx := g.owns_ctx
	g.owns_ctx = saved_owns_ctx

	if owns_ctx {
		// modify `context`, work on stack copy
		in_param := '${c_ty_context}* ${c_ctx_in_var}'
		g.fns.writeln('${sig.replace_once('${c_ty_context}* ${c_ctx_var}', in_param)} {')
		g.fns.writeln('\t${c_ty_context} ${c_ctx_own_var} = *${c_ctx_in_var};')
		g.fns.writeln('\t${c_ty_context}* ${c_ctx_var} = &${c_ctx_own_var};')
	} else {
		g.fns.writeln('${sig} {')
	}
	g.fns.writeln('\t(void)${c_ctx_var};')
	g.fns.write_string(body_b.str())
	g.fns.writeln('}')
}

// c_callback returns the fn `key` as a `ptr_type` C callback.
fn (mut g Gen) c_callback(key string, ptr_type string) string {
	fe := g.find_fn(key) or { panic('(${@FILE_LINE}) unknown fn "${key}"') }
	if fe.foreign.present {
		return '(${ptr_type})(${g.unique_fn_c_name(key)})'
	}
	name := g.unique_fn_c_name(key)
	tramp := '${c_callback_prefix}${name}'
	saved_ctx := '${c_callback_prefix}ctx_${name}'
	if !g.emitted[tramp] {
		g.emitted[tramp] = true
		ret := if rt := fe.return_type.get() { g.c_type(rt) } else { c_ty_void }
		mut params := []string{}
		mut args := ['&${c_ctx_own_var}']
		for i, _ in fe.params {
			params << g.c_decl(g.effective_param_type(fe, i), '__a${i}')
			args << '__a${i}'
		}
		pstr := if params.len == 0 { c_ty_void } else { params.join(', ') }
		call := '${name}(${args.join(', ')});'
		g.globals.writeln('static ${c_ty_context} ${saved_ctx};')
		g.protos.writeln('static ${ret} ${tramp}(${pstr});')
		g.fns.writeln('static ${ret} ${tramp}(${pstr}) {')
		g.fns.writeln('\t${c_ty_context} ${c_ctx_own_var} = ${saved_ctx};')
		g.fns.writeln(if ret == c_ty_void { '\t${call}' } else { '\treturn ${call}' })
		g.fns.writeln('}')
	}
	return '(${saved_ctx} = *${c_ctx_var}, (${ptr_type})${tramp})'
}

// TODO: this hackery should not be necessary. `arguments` and calls to it should be pure W...
// emit_runtime_arguments emits a C version of `arguments(a)`.
// Building a `[]string` from `argc`/`argv` captured in the generated `main`.
fn (mut g Gen) emit_runtime_arguments(sig string, aname string) {
	g.uses_runtime_args = true
	// NOTE: these are declared in globals section (before fn bodies) in `main`...
	g.globals.writeln('static ${c_ty_i32} __w_prog_argc;')
	g.globals.writeln('static ${c_ty_u8}** __w_prog_argv;')
	g.fns.writeln('${sig} {')
	// every element is a copy allocated via `a` (or `context.@allocator`), like the W body does
	alloc := g.unique_fn_c_name('${w.c_mem_scope_id}.${w.c_allocator_ident}.alloc')
	pick := '(${aname}.${c_field('on_alloc')} ? ${aname} : ${c_ctx_var}->${c_field(w.c_allocator_field)})'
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

fn (mut g Gen) gen_stmt(mut b strings.Builder, id ast.StmtId) {
	stmt := g.a.stmt(id)
	match stmt {
		ast.BlockStmt {
			if stmt.is_scoped {
				g.line(mut b, '{')
				g.indent++
				g.push_scope()
			}
			for sid in stmt.body {
				g.gen_stmt(mut b, sid)
			}
			if stmt.is_scoped {
				g.pop_scope()
				g.indent--
				g.line(mut b, '}')
			}
		}
		ast.DeclStmt {
			g.gen_decl_stmt(mut b, stmt)
		}
		ast.ExprStmt {
			e := g.a.expr(stmt.expr)
			if e is ast.IfExpr {
				g.gen_if(mut b, e, '')
			} else if e is ast.CallExpr && (e as ast.CallExpr).is_spawn {
				g.gen_discarded_spawn(mut b, e as ast.CallExpr)
			} else if g.try_discarded_or_call(mut b, e) {
				// or-block emitted with no temporary
			} else {
				s := g.gen_expr(stmt.expr)
				g.flush_pending(mut b)
				g.line(mut b, '${s};')
			}
		}
		ast.ReturnStmt {
			if rt := g.cur_ret {
				if is_opt_res(rt) {
					g.gen_result_return(mut b, stmt, rt)
					return
				}
			}
			if stmt.expr == ast.c_nothing {
				g.line(mut b, 'return;')
			} else {
				s := g.gen_expr(stmt.expr)
				g.flush_pending(mut b)
				g.line(mut b, 'return ${s};')
			}
		}
		ast.PrintStmt {
			g.gen_print(mut b, stmt)
		}
		ast.ForStmt {
			g.gen_for(mut b, stmt)
		}
		ast.BreakStmt {
			if stmt.label != '' {
				g.line(mut b, 'goto ${g.loop_labels[stmt.label]}_break;')
			} else {
				g.line(mut b, 'break;')
			}
		}
		ast.ContinueStmt {
			if stmt.label != '' {
				g.line(mut b, 'goto ${g.loop_labels[stmt.label]}_continue;')
			} else {
				g.line(mut b, 'continue;')
			}
		}
		ast.AssertStmt {
			// comptime `$if` compile of the program AST, `finalize` rewrites asserts later (`cat/assert.w`)
		}
		ast.ContextPushStmt {
			g.owns_ctx = true
			g.line(mut b, '{ ${c_ty_context} __saved_ctx = *${c_ctx_var};')
			g.indent++
			g.gen_stmt(mut b, stmt.body)
			g.indent--
			g.line(mut b, '*${c_ctx_var} = __saved_ctx; }')
		}
		ast.DeferStmt {
			panic('(${@FILE_LINE}) DeferStmt should have been rewritten by CAT:\n${stmt}')
		}
		ast.SemicolonStmt, ast.MarkStmt, ast.ErrorStmt {}
		else {
			g.line(mut b, '/* TODO stmt: ${stmt.type_name()} */')
		}
	}
}

fn (mut g Gen) decl_type(s ast.DeclStmt) types.Type {
	if !s.type_hint.is_unknown() {
		return g.resolve_type(s.type_hint)
	}
	ti := g.infer(s.value)

	is_bare_void := ti.unwrap_alias().is_void()
	is_nil := ti.unwrap_alias().is_nil()
	if !ti.is_unknown() && !is_bare_void && !is_nil && !g.is_bare_collection_struct(ti) {
		return ti
	}
	var_opt, _ := g.facts.find_var(s.ident, ScopeKey.from_id(s.scope_id))
	if v := var_opt {
		rt := g.resolve_type(v.type)
		if !rt.is_unknown() && rt !is types.Deferred {
			return rt
		}
	}
	return ti
}

fn (g &Gen) is_bare_collection_struct(t types.Type) bool {
	base := t.unwrap_alias().with_refs(0)
	if base is types.Struct {
		return base.ident in [w.c_builtin_array_ident, w.c_builtin_map_ident]!
	}
	return false
}

fn (mut g Gen) gen_decl_stmt(mut b strings.Builder, s ast.DeclStmt) {
	if s.foreign.present {
		return
	}

	val := g.a.expr(s.value)
	if val is ast.FnExpr && !val.is_anonymous {
		return
	}
	if g.try_unwrap_decl(mut b, s) {
		return
	}
	t := g.decl_type(s)
	if s.ident == w.c_ignore_ident {
		if s.value != ast.c_nothing {
			val_s := g.gen_expr(s.value)
			g.flush_pending(mut b)
			g.line(mut b, '(void)(${val_s});')
		}
		return
	}
	name := mangle(c_prefix_var, s.ident)
	if !t.is_unknown() {
		g.local_types[s.ident] = t
	}
	already := g.is_declared(name)
	if s.value == ast.c_nothing {
		if !already {
			g.mark_declared(name)
			g.line(mut b, '${g.c_decl(t, name)};')
		}
		return
	}
	val_s := g.gen_expr(s.value)
	g.flush_pending(mut b)
	if already {
		g.line(mut b, '${name} = ${val_s};')
	} else {
		g.mark_declared(name)
		g.line(mut b, '${g.c_decl(t, name)} = ${val_s};')
	}
}

fn (mut g Gen) gen_if(mut b strings.Builder, e ast.IfExpr, assign_to string) {
	// `if x := opt_or_result() { ... } else { ... }` (option/result unwrap).
	if e.unwrap_ident != '' {
		g.gen_if_unwrap(mut b, e, assign_to)
		return
	}
	cond_s := g.gen_expr(e.cond)
	g.flush_pending(mut b)
	g.line(mut b, 'if (${cond_s}) {')
	g.indent++
	g.gen_branch_body(mut b, e.body, assign_to)
	g.indent--
	mut nested := 0 // `} else {` levels opened for `else if` conditions with a prelude
	for elif in e.elseif {
		if elif.prelude.len > 0 {
			g.line(mut b, '} else {')
			g.indent++
			for sid in elif.prelude {
				g.gen_stmt(mut b, sid)
			}
			cond_elif_s := g.gen_expr(elif.cond)
			g.flush_pending(mut b)
			g.line(mut b, 'if (${cond_elif_s}) {')
			nested++
		} else {
			g.line(mut b, '} else if (${g.gen_expr(elif.cond)}) {')
		}
		g.indent++
		g.gen_branch_body(mut b, elif.body, assign_to)
		g.indent--
	}
	if e.else != ast.c_nothing {
		g.line(mut b, '} else {')
		g.indent++
		g.gen_branch_body(mut b, e.else, assign_to)
		g.indent--
	}
	g.line(mut b, '}')
	for _ in 0 .. nested {
		g.indent--
		g.line(mut b, '}')
	}
}

// gen_branch_body emits a branch block. When `assign_to` is set, the branch's trailing
// expression value is assigned to it (if-expression form).
fn (mut g Gen) gen_branch_body(mut b strings.Builder, body_id ast.StmtId, assign_to string) {
	g.push_scope()
	defer {
		g.pop_scope()
	}
	body := g.a.stmt(body_id)
	if assign_to == '' {
		g.gen_stmt(mut b, body_id)
		return
	}
	if body is ast.BlockStmt {
		for i, sid in body.body {
			last := i == body.body.len - 1
			st := g.a.stmt(sid)
			// A trailing call to "no return" / void (e.g. `panic(...)`/`exit(...)`)
			if last && st is ast.ExprStmt && !g.is_call_to_no_return(st.expr) {
				s := g.gen_expr(st.expr)
				g.flush_pending(mut b)
				g.line(mut b, '${assign_to} = ${s};')
			} else {
				g.gen_stmt(mut b, sid)
			}
		}
	}
}

// is_call_to_no_return returns `true` if `id` is a call to a resolved function with no return / void (e.g. `panic(...)`/`exit(...)`)
fn (mut g Gen) is_call_to_no_return(id ast.ExprId) bool {
	e := g.a.expr(id)
	if e !is ast.CallExpr {
		return false
	}
	ce := e as ast.CallExpr
	ct := g.infer(ce.callee).unwrap_alias()
	if ct is types.FnType {
		if _ := ct.return_type.get() {
			return false
		}
		return true
	}
	callee := g.a.expr(ce.callee)
	if callee is ast.IdentExpr {
		key := g.resolve_fn_key(callee.value, callee.scope_id) or { return false }
		fe := g.find_fn(key) or { return false }
		if _ := fe.return_type.get() {
			return false
		}
		return true
	}
	return false
}

// gen_if_unwrap emits `if x := opt() { body } else { else }`.
fn (mut g Gen) gen_if_unwrap(mut b strings.Builder, e ast.IfExpr, assign_to string) {
	cond := g.a.expr(e.cond)
	inner := if cond is ast.CallExpr {
		crt := g.call_return_type(cond) or { types.c_type_unknown }
		crt.unwrap_option_result()
	} else {
		g.infer(e.cond).unwrap_option_result()
	}
	res := g.result_type_name(inner)
	tmp := g.new_tmp()
	cond_c := if cond is ast.CallExpr { g.gen_call_raw(cond) } else { g.gen_expr(e.cond) }
	g.line(mut b, '${res} ${tmp} = ${cond_c};')
	g.line(mut b, 'if (${tmp}.${c_res_state} == ${c_res_state_ok}) {')
	g.indent++
	if e.unwrap_ident != '_' {
		g.line(mut b, '${g.c_decl(inner, mangle(c_prefix_var, e.unwrap_ident))} = ${tmp}.${c_res_val};')
	}
	g.gen_branch_body(mut b, e.body, assign_to)
	g.indent--
	if e.else != ast.c_nothing {
		g.line(mut b, '} else {')
		g.indent++
		g.gen_branch_body(mut b, e.else, assign_to)
		g.indent--
	}
	g.line(mut b, '}')
}

// inline_stmt writes a `for` init statement (decl/expr) without a trailing `;` or newline.
fn (mut g Gen) inline_stmt(id ast.StmtId) string {
	st := g.a.stmt(id)
	match st {
		ast.DeclStmt {
			t := g.decl_type(st)
			if !t.is_unknown() {
				g.local_types[st.ident] = t
			}
			name := mangle(c_prefix_var, st.ident)
			if st.value == ast.c_nothing {
				return g.c_decl(t, name)
			}
			return '${g.c_decl(t, name)} = ${g.gen_expr(st.value)}'
		}
		ast.ExprStmt {
			return g.gen_expr(st.expr)
		}
		else {
			return ''
		}
	}
}

fn (mut g Gen) gen_for(mut b strings.Builder, s ast.ForStmt) {
	if s.label == '' {
		g.gen_for_loop(mut b, s, '')
		return
	}
	// `<label>: for` (`goto` labels around the loop)
	prev := g.loop_labels[s.label] or { '' }
	c_label := '${g.new_tmp()}_${s.label}'
	g.loop_labels[s.label] = c_label
	g.gen_for_loop(mut b, s, c_label)
	g.line(mut b, '${c_label}_break: ;')
	if prev == '' {
		g.loop_labels.delete(s.label)
	} else {
		g.loop_labels[s.label] = prev
	}
}

fn (mut g Gen) gen_for_loop(mut b strings.Builder, s ast.ForStmt, c_label string) {
	match s.style {
		.while {
			if s.prelude.len > 0 {
				g.line(mut b, 'for (;;) {')
				g.indent++
				g.gen_for_prelude_and_cond(mut b, s, if s.cond == ast.c_nothing {
					'true'
				} else {
					g.gen_expr(s.cond)
				})
			} else {
				cond := if s.cond == ast.c_nothing { 'true' } else { g.gen_expr(s.cond) }
				g.line(mut b, 'while (${cond}) {')
				g.indent++
			}
			g.gen_for_body(mut b, s.body, c_label)
			g.indent--
			g.line(mut b, '}')
		}
		.for {
			init_s := if s.init == ast.c_nothing { '' } else { g.inline_stmt(s.init) }
			incr_s := if s.incr == ast.c_nothing { '' } else { g.gen_expr(s.incr) }
			if s.prelude.len > 0 {
				// NOTE: the increment stays in the loop header so `continue` works
				g.line(mut b, 'for (${init_s}; ; ${incr_s}) {')
				g.indent++
				g.gen_for_prelude_and_cond(mut b, s, if s.cond == ast.c_nothing {
					''
				} else {
					g.gen_expr(s.cond)
				})
			} else {
				cond_s := if s.cond == ast.c_nothing { '' } else { g.gen_expr(s.cond) }
				g.line(mut b, 'for (${init_s}; ${cond_s}; ${incr_s}) {')
				g.indent++
			}
			g.gen_for_body(mut b, s.body, c_label)
			g.indent--
			g.line(mut b, '}')
		}
		.for_in_range {
			ident := if s.ident == w.c_ignore_ident {
				g.new_tmp()
			} else {
				mangle(c_prefix_var, s.ident)
			}
			start_t := g.infer(s.cond)
			ct := g.c_type(start_t)
			if s.prelude.len > 0 {
				g.line(mut b, 'for (${ct} ${ident} = ${g.gen_expr(s.cond)}; ; ${ident}++) {')
				g.indent++
				g.gen_for_prelude_and_cond(mut b, s, '${ident} < ${g.gen_expr(s.incr)}')
			} else {
				g.line(mut b, 'for (${ct} ${ident} = ${g.gen_expr(s.cond)}; ${ident} < ${g.gen_expr(s.incr)}; ${ident}++) {')
				g.indent++
			}
			g.gen_for_body(mut b, s.body, c_label)
			g.indent--
			g.line(mut b, '}')
		}
		.for_in_array {
			g.line(mut b, '/* TODO for_in_array (should be desugared) */')
		}
	}
}

fn (mut g Gen) gen_for_prelude_and_cond(mut b strings.Builder, s ast.ForStmt, cond string) {
	for sid in s.prelude {
		g.gen_stmt(mut b, sid)
	}
	if cond != '' {
		g.flush_pending(mut b)
		g.line(mut b, 'if (!(${cond})) { break; }')
	}
}

fn (mut g Gen) gen_for_body(mut b strings.Builder, body_id ast.StmtId, c_label string) {
	g.push_scope()
	defer {
		g.pop_scope()
	}
	body := g.a.stmt(body_id)
	if body is ast.BlockStmt {
		for sid in body.body {
			g.gen_stmt(mut b, sid)
		}
	} else {
		g.gen_stmt(mut b, body_id)
	}
	if c_label != '' {
		g.flush_pending(mut b)
		g.line(mut b, '${c_label}_continue: ;')
	}
}
