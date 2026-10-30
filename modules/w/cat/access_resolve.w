// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.facts
$import w.types

$if @d.time_cat || @d.time_all {
	$import time
}

struct AccessRevision {
	facts     &facts.Facts = nil
	exprs_len int
	stmts_len int
	revision  u64
}

fn (c &Cat) access_revision(code_ast &ast.Ast) AccessRevision {
	return AccessRevision{
		facts:     c.facts
		exprs_len: code_ast.exprs.len
		stmts_len: code_ast.stmts.len
		revision:  code_ast.revision
	}
}

fn (c &Cat) access_is_current(code_ast &ast.Ast) bool {
	if code_ast.scope_id !in c.access_revisions || code_ast.scope_id !in c.facts.access_table {
		return false
	}
	return c.access_revisions[code_ast.scope_id] == c.access_revision(code_ast)
}

// resolve_access records every call, member and identifier access in `code_ast` in `facts.access_table`.
pub fn (c &Cat) resolve_access(code_ast &ast.Ast) {
	defer {
		c.access_revisions[code_ast.scope_id] = c.access_revision(code_ast)
	}
	c.collect_const_keys(code_ast, code_ast.body)
	for _, mod_ast in c.facts.modules {
		c.collect_const_keys(mod_ast.code_ast, mod_ast.code_ast.body)
	}

	// Locate every `$run <CallExpr>` to avoid doing `-1` rt_calls later
	comptime_call_ids := #[int]bool{@allocator: c.allocator}
	defer {
		comptime_call_ids.free()
	}
	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr.kind == .comptime_expr {
			if expr.data.ct.ct_ident == .run {
				inner := code_ast.expr(expr.data.ct.left)
				if inner.kind == .call {
					comptime_call_ids[expr.data.ct.left] = true
				}
			}
		}
	}

	// Do `MemberExpr`s first so the Call/Ref pass can read each MemberExpr's `method_scope_id`.
	// Should make it possible to detect stuff like method name typo's...
	for i := ast.ExprId(1); i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr.kind == .member {
			c.resolve_one_member(code_ast, i, expr)
		}
	}

	for i := ast.ExprId(1); i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		match expr.kind {
			.call {
				contrib := if i in comptime_call_ids {
					facts.Usage{
						ct_calls: 1
					}
				} else {
					facts.Usage{
						rt_calls: 1
					}
				}
				c.record_call(code_ast, i, expr, contrib)
			}
			.ident {
				c.record_ref_ident(code_ast.scope_id, i, expr)
			}
			else {}
		}
	}
}

// compute_reachable rebuilds `c.reachable`.
pub fn (c &Cat) compute_reachable(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat compute_reachable took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	fn_keys := #[string]bool{@allocator: c.allocator}
	c.collect_fn_keys(code_ast, code_ast.body, fn_keys)
	for _, mod_ast in c.facts.modules {
		c.collect_fn_keys(mod_ast.code_ast, mod_ast.code_ast.body, fn_keys)
	}

	for k, _ in c.const_keys {
		fn_keys[k] = true
	}
	roots := []string{@allocator: c.allocator}
	if c.facts.code.has_fn_main {
		roots << w.c_main_fn_scope_id
	}
	if c.facts.code.has_spawn && c.env.backend == .c {
		roots << c.facts.intern('${w.c_async_scope_id}.${w.c_async_thread_start_fn}'@(c.allocator))
		roots << c.facts.intern('${w.c_async_scope_id}.${w.c_async_thread_detach_fn}'@(c.allocator))
		roots << c.facts.intern('${w.c_async_scope_id}.${w.c_async_yield_fn}'@(c.allocator))
		roots << c.facts.intern('${w.c_mem_scope_id}.${w.c_mem_thread_arena_fn}'@(c.allocator))
		roots << c.facts.intern('${w.c_mem_scope_id}.${w.c_mem_thread_arena_end_fn}'@(c.allocator))
	}
	c.reachable.free()
	c.reachable = c.facts.reachable_decls(fn_keys, roots)
	fn_keys.free()
	roots.free()
}

// remove_unreachable_decls drops dead declarations so all backends emit only live code
pub fn (c &Cat) remove_unreachable_decls(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat remove_unreachable_decls took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	code_ast.body = c.prune_unreachable_decls(code_ast, code_ast.body)
	for _, m in c.facts.modules {
		if m.code_ast.body.len == 0 {
			continue
		}
		m.code_ast.body = c.prune_unreachable_decls(m.code_ast, m.code_ast.body)
	}
	c.remove_unreachable_structs(code_ast)
}

// TODO: remove enums and aliases somehow?
fn (c &Cat) remove_unreachable_structs(code_ast &ast.Ast) {
	struct_keys := #[string]bool{@allocator: c.allocator}
	defer {
		struct_keys.free()
	}
	c.collect_struct_keys(code_ast, code_ast.body, struct_keys)
	for _, mod_ast in c.facts.modules {
		c.collect_struct_keys(mod_ast.code_ast, mod_ast.code_ast.body, struct_keys)
	}
	if struct_keys.len == 0 {
		return
	}
	for {
		referenced := #[string]bool{@allocator: c.allocator}
		c.collect_ast_type_refs(code_ast, code_ast.body, referenced)
		for _, mod_ast in c.facts.modules {
			c.collect_ast_type_refs(mod_ast.code_ast, mod_ast.code_ast.body, referenced)
		}
		new_body := c.prune_structs(code_ast, code_ast.body, struct_keys, referenced)
		removed := new_body.len != code_ast.body.len
		if removed {
			code_ast.body.free()
			code_ast.body = new_body
		} else {
			new_body.free()
		}
		for _, m in c.facts.modules {
			pruned := c.prune_structs(m.code_ast, m.code_ast.body, struct_keys, referenced)
			if pruned.len != m.code_ast.body.len {
				m.code_ast.body.free()
				m.code_ast.body = pruned
				removed = true
			} else {
				pruned.free()
			}
		}
		referenced.free()
		if !removed {
			break
		}
	}
}

fn (c &Cat) collect_struct_keys(code_ast &ast.Ast, body []ast.StmtId, struct_keys #[string]bool) {
	for _, sid in body {
		st := code_ast.stmt(sid)
		if st.kind == .struct_decl {
			struct_keys[c.facts.intern('${code_ast.struct_decl_data(st).scope_id}.${code_ast.struct_decl_data(st).ident}'@(c.allocator))] = true
		}
	}
}

fn (c &Cat) collect_ast_type_refs(code_ast &ast.Ast, body []ast.StmtId, referenced #[string]bool) {
	key := code_ast.scope_id
	for _, sid in body {
		c.collect_type_refs_stmt(code_ast, sid, key, referenced)
	}
}

// prune_structs returns `body` without the struct declarations `referenced` does not name.
// NOTE: the host prunes the AST's body in place and reports whether it removed any, the port
// returns the pruned body, a shorter one means something was removed.
fn (c &Cat) prune_structs(code_ast &ast.Ast, body []ast.StmtId, struct_keys #[string]bool, referenced #[string]bool) []ast.StmtId {
	kept := []ast.StmtId{cap: body.len, @allocator: code_ast.allocator}
	for _, sid in body {
		st := code_ast.stmt(sid)
		if st.kind == .struct_decl {
			k := c.facts.intern('${code_ast.struct_decl_data(st).scope_id}.${code_ast.struct_decl_data(st).ident}'@(c.allocator))
			if k in struct_keys && k !in referenced {
				struct_keys.delete(k)
				continue
			}
		}
		kept << sid
	}
	return kept
}

fn (c &Cat) add_type_ref(unresolved types.TypeId, key string, referenced #[string]bool) {
	if unresolved <= 0 {
		return
	}
	t := c.facts.resolve_type(unresolved, key, ptr: false)
	base := c.types_reg.with_refs(t, 0)
	rec := c.types_reg.get(base)
	match rec.kind {
		.array {
			c.add_type_ref(rec.data.wrap.value_type, key, referenced)
			// a `[]T` value is a builtin `array`
			referenced[c.facts.intern('${w.c_global_ident}.${w.c_builtin_array_ident}'@(c.allocator))] = true
			return
		}
		.option, .result {
			c.add_type_ref(rec.data.wrap.value_type, key, referenced)
			// an option/result value holds the `IError` of a failed call
			referenced[c.facts.intern('${w.c_global_ident}.${w.c_builtin_ierror_ident}'@(c.allocator))] = true
			return
		}
		.fixed_array {
			c.add_type_ref(rec.data.fa.value_type, key, referenced)
			return
		}
		.map_type {
			c.add_type_ref(rec.data.mp.key_type, key, referenced)
			c.add_type_ref(rec.data.mp.value_type, key, referenced)
			// a `#[K]V` value is a builtin `map`
			referenced[c.facts.intern('${w.c_global_ident}.${w.c_builtin_map_ident}'@(c.allocator))] = true
			return
		}
		.fn_type {
			c.add_type_ref(rec.data.fnt.return_type, key, referenced)
			for _, p in rec.data.fnt.params {
				c.add_type_ref(p.tid, key, referenced)
			}
			return
		}
		else {}
	}
	sid := c.facts.scope_id_of(t, key)
	if sid != '' {
		referenced[sid] = true
	}
}

fn (c &Cat) collect_type_refs_stmt(code_ast &ast.Ast, id ast.StmtId, key string, referenced #[string]bool) {
	if id == ast.c_nothing {
		return
	}
	st := code_ast.stmt(id)
	match st.kind {
		.decl {
			if !c.types_reg.is_unknown(st.data.decl.type_hint_tid) && st.data.decl.type_hint_tid > 0 {
				c.add_type_ref(st.data.decl.type_hint_tid, key, referenced)
			} else {
				decl_key := if st.data.decl.scope_id != '' { st.data.decl.scope_id } else { key }
				var_tid := c.facts.find_var(st.data.decl.ident, decl_key)
				if var_tid > 0 {
					c.add_type_ref(var_tid, decl_key, referenced)
				}
			}
			value := code_ast.expr(st.data.decl.value)
			if value.kind == .fn_expr {
				for _, p in code_ast.fn_data(value).params {
					c.add_type_ref(p.tid, key, referenced)
				}
				c.add_type_ref(code_ast.fn_data(value).return_tid, key, referenced)
				c.collect_type_refs_stmt(code_ast, code_ast.fn_data(value).body, key, referenced)
			} else {
				c.collect_type_refs_expr(code_ast, st.data.decl.value, key, referenced)
			}
		}
		.struct_decl {
			for _, f in code_ast.struct_decl_data(st).struct_fields {
				c.add_type_ref(f.tid, key, referenced)
				c.collect_type_refs_expr(code_ast, f.default_id, key, referenced)
			}
		}
		.alias_decl {
			c.add_type_ref(st.data.alias_decl.target_tid, key, referenced)
		}
		.block {
			for _, sid in st.data.block.body {
				c.collect_type_refs_stmt(code_ast, sid, key, referenced)
			}
		}
		.expr_stmt, .assert_stmt, .return_stmt {
			c.collect_type_refs_expr(code_ast, st.data.es.expr, key, referenced)
		}
		.print_stmt {
			c.collect_type_refs_expr(code_ast, st.data.print.expr, key, referenced)
		}
		.for_stmt {
			c.collect_type_refs_stmt(code_ast, st.data.for.init, key, referenced)
			c.collect_type_refs_expr(code_ast, st.data.for.cond, key, referenced)
			c.collect_type_refs_expr(code_ast, st.data.for.incr, key, referenced)
			c.collect_type_refs_stmt(code_ast, st.data.for.stmt_body, key, referenced)
		}
		.context_push, .defer_stmt {
			c.collect_type_refs_stmt(code_ast, st.data.defer.stmt_body, key, referenced)
		}
		else {}
	}
}

fn (c &Cat) collect_type_refs_expr(code_ast &ast.Ast, id ast.ExprId, key string, referenced #[string]bool) {
	if id == ast.c_nothing {
		return
	}
	e := code_ast.expr(id)
	match e.kind {
		.struct_init {
			lookup_key := if e.data.struct_ini.origin_scope_id != '' { e.data.struct_ini.origin_scope_id } else { key }
			r := c.facts.find_object(e.data.struct_ini.value, lookup_key)
			if r.found() && c.facts.object_at(r.si, r.oi).kind == .type_obj {
				referenced[c.facts.intern('${c.facts.scopes[r.si].name}.${e.data.struct_ini.value}'@(c.allocator))] = true
			}
			for _, kv in e.data.struct_ini.kvs {
				c.collect_type_refs_expr(code_ast, kv.value, key, referenced)
			}
		}
		.cast_expr {
			c.add_type_ref(e.data.group.tid, key, referenced)
			c.collect_type_refs_expr(code_ast, e.data.group.left, key, referenced)
		}
		.infix, .assign {
			c.collect_type_refs_expr(code_ast, e.data.infix.left, key, referenced)
			c.collect_type_refs_expr(code_ast, e.data.infix.right, key, referenced)
		}
		.prefix {
			c.collect_type_refs_expr(code_ast, e.data.prefix.right, key, referenced)
		}
		.group {
			c.collect_type_refs_expr(code_ast, e.data.group.left, key, referenced)
		}
		.comptime_expr {
			// NOTE: port: a `$sizeof(<T>)` the CAT leaves for `cgen` type in `poly_args`
			for _, pa in e.data.ct.poly_args {
				c.add_type_ref(pa, key, referenced)
			}
			c.collect_type_refs_expr(code_ast, e.data.ct.left, key, referenced)
		}
		.member {
			c.collect_type_refs_expr(code_ast, e.data.ident.left, key, referenced)
		}
		.index {
			c.collect_type_refs_expr(code_ast, e.data.index.left, key, referenced)
			c.collect_type_refs_expr(code_ast, e.data.index.right, key, referenced)
			c.collect_type_refs_stmt(code_ast, e.data.index.or_block, key, referenced)
		}
		.call {
			c.add_type_ref(e.data.call.thread_tid, key, referenced)
			c.collect_type_refs_expr(code_ast, e.data.call.left, key, referenced)
			for _, arg in e.data.call.exprs {
				c.collect_type_refs_expr(code_ast, arg, key, referenced)
			}
			c.collect_type_refs_stmt(code_ast, e.data.call.or_block, key, referenced)
		}
		.array_init {
			c.add_type_ref(e.data.array_ini.tid, key, referenced)
			for _, ex in e.data.array_ini.exprs {
				c.collect_type_refs_expr(code_ast, ex, key, referenced)
			}
			c.collect_type_refs_expr(code_ast, e.data.array_ini.init_id, key, referenced)
			c.collect_type_refs_expr(code_ast, e.data.array_ini.cap_id, key, referenced)
			c.collect_type_refs_expr(code_ast, e.data.array_ini.len_id, key, referenced)
		}
		.if_expr {
			c.collect_type_refs_expr(code_ast, e.data.if.match_expr, key, referenced)
			c.collect_type_refs_expr(code_ast, e.data.if.cond, key, referenced)
			c.collect_type_refs_stmt(code_ast, e.data.if.body, key, referenced)
			for _, elif in e.data.if.elseif {
				c.collect_type_refs_expr(code_ast, elif.cond, key, referenced)
				c.collect_type_refs_stmt(code_ast, elif.body, key, referenced)
			}
			c.collect_type_refs_stmt(code_ast, e.data.if.else_id, key, referenced)
		}
		else {}
	}
}

// prune_unreachable_decls returns `body` without the declarations `c.reachable` does not hold.
fn (c &Cat) prune_unreachable_decls(code_ast &ast.Ast, body []ast.StmtId) []ast.StmtId {
	kept := []ast.StmtId{cap: body.len, @allocator: code_ast.allocator}
	for _, stmt_id in body {
		st := code_ast.stmt(stmt_id)
		if st.kind == .decl {
			value := code_ast.expr(st.data.decl.value)
			if value.kind == .fn_expr {
				fn_scope_id := ast.fn_scope_id(c.types_reg, code_ast.fn_data(value))
				if fn_scope_id !in c.reachable {
					if code_ast.fn_data(value).is_method {
						c.facts.remove_unused_method(fn_scope_id, code_ast.fn_data(value).value)
					}
					code_ast.delete_stmt(stmt_id)
					continue
				}
			} else {
				// Top-level const/var: drop when never referenced.
				key := '${st.data.decl.scope_id}.${st.data.decl.ident}' // scratch
				drop := key in c.const_keys && key !in c.reachable
				context.@allocator.free(key.str)
				if drop {
					continue
				}
			}
		}
		kept << stmt_id
	}
	body.free()
	return kept
}

fn (c &Cat) collect_fn_keys(code_ast &ast.Ast, body []ast.StmtId, keys #[string]bool) {
	for _, stmt_id in body {
		st := code_ast.stmt(stmt_id)
		if st.kind == .decl {
			value := code_ast.expr(st.data.decl.value)
			if value.kind == .fn_expr {
				keys[ast.fn_scope_id(c.types_reg, code_ast.fn_data(value))] = true
			}
		}
	}
}

fn (c &Cat) resolve_one_member(code_ast &ast.Ast, id ast.ExprId, expr ast.Expr) {
	if expr.data.ident.scope_id == '' {
		panic('(${@code.file}:${@code.line}) MemberExpr ExprId=${id} ident=`${expr.data.ident.value}` has blank scope_id')
	}
	key := expr.data.ident.scope_id
	left_expr := code_ast.expr(expr.data.ident.left)
	ident := expr.data.ident.value

	if left_expr.kind == .ident {
		mk := c.module_body_index(left_expr.data.ident.value, key)
		if mk != '' {
			module := c.facts.modules[mk]
			module_scope_id := module.code_ast.scope_id
			// `pos.line == 0` is compiler injected nodes (e.g. rewrite added), only check user space source access
			if expr.pos.line > 0 && !c.module_symbol_access(module.code_ast, ident) {
				code_ast.errors << w.make_error(.cat, '`${left_expr.data.ident.value}.${ident}` is private to module `${left_expr.data.ident.value}`. Make it `pub` to export it',
					pos: expr.pos
				)
			} else if expr.pos.line > 0 && !c.is_module_top_level_decl(module.code_ast, ident)
				&& !c.ident_is_object(left_expr.data.ident.value, key) {
				code_ast.errors << w.make_error(.cat, '`${ident}` is not declared in module `${left_expr.data.ident.value}`',
					pos: expr.pos
				)
			}
			c.record_module_const_ref(code_ast, expr, module_scope_id)
			c.record_module_fn_ref(code_ast, expr, module_scope_id)
			return
		}
	}

	if access := c.infer.resolve_enum_member_access(code_ast, expr, key) {
		if !c.types_reg.has_field(access.enum_tid, ident) {
			return
		}
		c.facts.set_access(code_ast.scope_id, id, facts.Access{
			kind:       .enum_value
			enum_ident: c.types_reg.bare_ident(access.enum_tid)
			enum_field: ident
			enum_value: c.types_reg.enum_field_value(access.enum_tid, ident)
		}, c.allocator)
		return
	}

	left_type := c.infer.infer_type_from_expr(code_ast, key, expr.data.ident.left) or { return }
	left_type_resolved := c.facts.resolve_type(left_type, key, ptr: false)
	resolved := c.facts.resolve_type(left_type_resolved, key)
	ref_kept := c.facts.resolve_type(left_type, key, ptr: false)
	if c.types_reg.is_ref(ref_kept) {
		bkind := c.types_reg.kind_of(c.types_reg.with_refs(ref_kept, 0))
		if bkind == .primitive || bkind == .void_type {
			resolved = ref_kept
		}
	}
	if c.types_reg.kind_of(resolved) == .alias_type && !c.types_reg.is_ref(resolved) {
		if c.record_alias_method(code_ast.scope_id, id, resolved, ident, key, key) {
			return
		}
	}

	target := if c.types_reg.kind_of(resolved) == .alias_type { c.facts.resolve_type(resolved, key, alias: true) } else { resolved }
	member_type := c.types_reg.default_type(target)

	if c.types_reg.kind_of(member_type) == .string_type && !c.types_reg.is_ref(member_type) {
		string_type := c.facts.find_type(w.c_builtin_string_ident, w.c_global_ident)
		if string_type > 0 {
			member_type = string_type
		}
	}

	def_type := c.member_def_type(left_expr, key) or { member_type }
	receiver_type := if c.types_reg.kind_of(resolved) == .alias_type { resolved } else { member_type }
	c.classify_member_access(code_ast, id, expr, member_type, def_type, receiver_type, key)
}

fn (c &Cat) member_def_type(left_expr ast.Expr, key string) ?types.TypeId {
	if left_expr.kind == .ident {
		v := c.facts.find_var(left_expr.data.ident.value, key)
		if v > 0 {
			// NOTE: port: resolved here, the host's scope objects hold resolved types
			return c.facts.resolve_type(v, key, ptr: false)
		}
	}
	return none
}

fn (c &Cat) record_module_const_ref(code_ast &ast.Ast, expr ast.Expr, module_scope_id string) {
	target := c.facts.intern('${module_scope_id}.${expr.data.ident.value}'@(c.allocator))
	if target !in c.const_keys {
		return
	}
	c.facts.add_synthetic(code_ast.scope_id, facts.Access{
		kind:            .const_ref
		parent_scope_id: expr.data.ident.scope_id
		target_scope_id: target
		contrib:         facts.Usage{
			references: 1
		}
	}, c.allocator)
}

// record_module_fn_ref records `module.fn` as a reference to the module fn.
fn (c &Cat) record_module_fn_ref(code_ast &ast.Ast, expr ast.Expr, module_scope_id string) {
	r := c.facts.find_object(expr.data.ident.value, module_scope_id)
	if !r.found() || c.facts.object_at(r.si, r.oi).kind != .fn_obj || c.facts.scopes[r.si].name != module_scope_id {
		return
	}
	c.facts.add_synthetic(code_ast.scope_id, facts.Access{
		kind:            .fn_ref
		parent_scope_id: expr.data.ident.scope_id
		target_scope_id: c.facts.intern('${module_scope_id}.${expr.data.ident.value}'@(c.allocator))
		contrib:         facts.Usage{
			references: 1
		}
	}, c.allocator)
}

// check_symbol_access errors when a `pub` declaration exposes/leaks a private (missing `pub`) within the same module.
fn (c &Cat) check_symbol_access(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat check_symbol_access took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	if code_ast.kind != .module {
		return
	}
	c.scan_module_access(code_ast)
	mod_scope := code_ast.scope_id
	exposed_by := #[string]string{@allocator: c.allocator}
	defer {
		exposed_by.free()
	}
	for _, stmt_id in code_ast.body {
		st := code_ast.stmt(stmt_id)
		match st.kind {
			.decl {
				if !st.data.decl.is_pub {
					continue
				}
				val := code_ast.expr(st.data.decl.value)
				if val.kind == .fn_expr {
					for i, p in code_ast.fn_data(val).params {
						if code_ast.fn_data(val).is_method && i == 0 {
							continue
						}
						c.check_symbol_access_leak_type(code_ast, mod_scope, p.tid, st.pos, st.data.decl.ident)
					}
					if code_ast.fn_data(val).return_tid > 0 {
						c.check_symbol_access_leak_type(code_ast, mod_scope, code_ast.fn_data(val).return_tid, st.pos, st.data.decl.ident)
					}
				} else if !c.types_reg.is_unknown(st.data.decl.type_hint_tid) && st.data.decl.type_hint_tid > 0 {
					c.check_symbol_access_leak_type(code_ast, mod_scope, st.data.decl.type_hint_tid, st.pos, st.data.decl.ident)
				}
			}
			.struct_decl {
				if !code_ast.struct_decl_data(st).is_pub {
					continue
				}
				for _, field in code_ast.struct_decl_data(st).struct_fields {
					c.check_symbol_access_leak_type(code_ast, mod_scope, field.tid, st.pos, code_ast.struct_decl_data(st).ident)
				}
			}
			.alias_decl {
				if !st.data.alias_decl.is_pub {
					continue
				}
				target_ident := c.types_reg.ident(st.data.alias_decl.target_tid)
				target := c.facts.intern('${mod_scope}.${target_ident}'@(c.allocator))
				private := target in c.decls.pub_decls && !c.decls.pub_decls[target]
				if !private || target !in c.decls.alias_exposable {
					c.check_symbol_access_leak_type(code_ast, mod_scope, st.data.alias_decl.target_tid, st.pos, st.data.alias_decl.ident)
					continue
				}
				if target in exposed_by {
					first := exposed_by[target]
					code_ast.errors << w.make_error(.cat, '`${target_ident}` is already exposed by `${w.c_keyword_alias_ident} ${first}`',
						pos:     st.pos
						details: w.Details{
							text: 'module is only allowed to expose type `pub ${w.c_keyword_alias_ident}` once. Use `${first}`'@error
						}
					)
					continue
				}
				exposed_by[target] = st.data.alias_decl.ident
			}
			else {}
		}
	}
}

fn (c &Cat) check_symbol_access_leak_type(code_ast &ast.Ast, mod_scope string, t types.TypeId, pos w.Pos, owner string) {
	ident := c.types_reg.ident(t)
	if ident == '' {
		return
	}
	key := '${mod_scope}.${ident}' // scratch
	leaks := key in c.decls.pub_decls && !c.decls.pub_decls[key]
	context.@allocator.free(key.str)
	if leaks {
		code_ast.errors << w.make_error(.cat, '`pub` declaration `${owner}` exposes private type `${ident}`. Mark `${ident}` as `pub` too',
			pos: pos
		)
	}
}

// record_alias_method records a `.method` access on an `alias`
fn (c &Cat) record_alias_method(ast_scope_id string, id ast.ExprId, alias_type types.TypeId, ident string, parent_scope_id string, key string) bool {
	alias_scope_id := c.facts.scope_id_of(alias_type, key)
	if alias_scope_id == '' {
		return false
	}
	r := c.facts.find_in_scope(ident, alias_scope_id)
	if !r.found() {
		return false
	}
	if c.facts.object_at(r.si, r.oi).kind != .fn_obj {
		return false
	}
	method_scope_id := c.facts.intern('${alias_scope_id}.${ident}'@(c.allocator))
	c.facts.set_access(ast_scope_id, id, facts.Access{
		kind:            .method
		parent_scope_id: parent_scope_id
		target_scope_id: method_scope_id
		contrib:         facts.Usage{
			references: 1
		}
		type_scope_id:   alias_scope_id
		method_scope_id: method_scope_id
	}, c.allocator)
	return true
}

// classify_member_access classifies access for `expr.ident` on `resolved`.
fn (c &Cat) classify_member_access(code_ast &ast.Ast, id ast.ExprId, expr ast.Expr, resolved types.TypeId, def_type types.TypeId, receiver_type types.TypeId, key string) {
	rec := c.types_reg.get(resolved)
	method_def_type := if c.types_reg.kind_of(receiver_type) == .alias_type { resolved } else { def_type }
	ident := expr.data.ident.value
	if rec.refs > 0 && rec.kind != .primitive && rec.kind != .void_type {
		return
	}
	match rec.kind {
		.struct_type {
			if c.type_rec_has_field(rec, ident) {
				c.record_field(code_ast, id, def_type, expr, key, types.Prim.unknown)
				return
			}
			c.record_method(code_ast, id, receiver_type, method_def_type, expr, key)
		}
		.union_type {
			if c.type_rec_has_field(rec, ident) {
				ft := c.types_reg.get(c.types_reg.unwrap_alias(c.types_reg.field_type(resolved, ident)))
				reinterpret_type := if ft.kind == .primitive && ft.refs == 0 { ft.data.prim.prim } else { types.Prim.unknown }
				c.record_field(code_ast, id, def_type, expr, key, reinterpret_type)
				return
			}
			c.record_method(code_ast, id, receiver_type, method_def_type, expr, key)
		}
		.enum_type {
			c.record_method(code_ast, id, receiver_type, method_def_type, expr, key)
		}
		.primitive {
			// primitives have no fields but member access could be a builtin method (e.g. `b.to_lower()`).
			c.try_record_method(code_ast, id, def_type, expr, key)
		}
		.array, .fixed_array {
			// generated (or user space) `[]T` method like `str()`
			method_scope_id := c.infer.array_method_scope_id(resolved, key, ident)
			if method_scope_id != '' {
				c.record_container_method(code_ast.scope_id, id, expr, method_scope_id)
				return
			}
			c.check_builtin_container_member(code_ast, expr, resolved, receiver_type, w.c_builtin_array_ident, key)
		}
		.map_type {
			method_scope_id := c.facts.scope_id_of_user_map_method(key, c.infer.concrete_container_ident(resolved, key), ident)
			if method_scope_id != '' {
				c.record_container_method(code_ast.scope_id, id, expr, method_scope_id)
				return
			}
			c.check_builtin_container_member(code_ast, expr, resolved, receiver_type, w.c_builtin_map_ident, key)
		}
		else {}
	}
}

// check_builtin_container_member checks that `expr.ident` is a field or method of the builtin `builtin_ident` struct.
fn (c &Cat) check_builtin_container_member(code_ast &ast.Ast, expr ast.Expr, resolved types.TypeId, receiver_type types.TypeId, builtin_ident string, key string) {
	ident := expr.data.ident.value
	if ident == '' || ident == w.c_str_method {
		return
	}
	if c.types_reg.kind_of(resolved) == .fixed_array {
		if ident == 'len' {
			return
		}
	} else {
		r := c.facts.find_object(builtin_ident, w.c_global_ident)
		if !r.found() {
			return
		}
		obj := c.facts.object_at(r.si, r.oi)
		if obj.kind != .type_obj || obj.tid <= 0 {
			return
		}
		builtin_rec := c.types_reg.get(obj.tid)
		if builtin_rec.kind == .struct_type && c.type_rec_has_field(builtin_rec, ident) {
			return
		}
		method_scope := '${c.facts.scopes[r.si].name}.${builtin_ident}' // scratch
		found := c.facts.find_in_scope(ident, method_scope).found()
		context.@allocator.free(method_scope.str)
		if found {
			return
		}
	}
	code_ast.errors << w.make_error(.cat, 'type ${c.member_type_name(receiver_type, key)} has no field or method `${ident}`',
		pos: expr.pos
	)
}

// record_container_method records a `.method` access on an array/map receiver.
fn (c &Cat) record_container_method(scope_id string, id ast.ExprId, expr ast.Expr, method_scope_id string) {
	c.facts.set_access(scope_id, id, facts.Access{
		kind:            .method
		parent_scope_id: expr.data.ident.scope_id
		target_scope_id: method_scope_id
		contrib:         facts.Usage{
			references: 1
		}
		method_scope_id: method_scope_id
	}, c.allocator)
}

// record_field records a `.field` access.
// `reinterpret_type` is used to have identical bits with C
fn (c &Cat) record_field(code_ast &ast.Ast, id ast.ExprId, def_type types.TypeId, expr ast.Expr, key string, reinterpret_type types.Prim) {
	scope_id := c.facts.scope_id_of(def_type, key)
	if scope_id == '' {
		panic('(${@code.file}:${@code.line}) cannot locate defining scope of type `${c.types_reg.ident(def_type)}` for field `${expr.data.ident.value}`')
	}
	c.facts.set_access(code_ast.scope_id, id, facts.Access{
		kind:             .field
		parent_scope_id:  expr.data.ident.scope_id
		type_scope_id:    scope_id
		reinterpret_type: reinterpret_type
	}, c.allocator)
}

// record_method records a `.method` access for `expr.ident`.
fn (c &Cat) record_method(code_ast &ast.Ast, id ast.ExprId, receiver_type types.TypeId, def_type types.TypeId, expr ast.Expr, key string) {
	if c.try_record_method(code_ast, id, def_type, expr, key) {
		return
	}
	if expr.data.ident.dyn_ident != ast.c_nothing {
		code_ast.errors << w.make_error(.cat, 'dynamic member access `.\$(<expr>)` could not be resolved at compile time',
			pos:     expr.pos
			details: w.Details{
				text: '`.\$(<expr>)` is only supported inside `\$for`'
			}
		)
		return
	}
	code_ast.errors << w.make_error(.cat, 'type ${c.member_type_name(receiver_type, key)} has no field or method `${expr.data.ident.value}`',
		pos: expr.pos
	)
}

// member_type_name returns `tid` (quoted).
fn (c &Cat) member_type_name(tid types.TypeId, key string) string {
	if c.types_reg.kind_of(tid) == .alias_type {
		target := c.facts.resolve_type(tid, key, alias: true, ptr: false)
		return '`${c.types_reg.ident(tid)}` (alias of `${c.types_reg.ident(target)}`)'@temp
	}
	return '`${c.types_reg.ident(tid)}`'@temp
}

// try_record_method records a `.method` access and returns `true` on success, `false` otherwise.
fn (c &Cat) try_record_method(code_ast &ast.Ast, id ast.ExprId, def_type types.TypeId, expr ast.Expr, key string) bool {
	ident := expr.data.ident.value
	if ident == '' {
		return false
	}
	scope_id := c.facts.scope_id_of(def_type, key)
	if scope_id == '' {
		return false
	}
	owner_scope_id := ''
	if c.facts.find_in_scope(ident, scope_id).found() {
		owner_scope_id = scope_id
	}
	if owner_scope_id == '' {
		// method declared *outside* the scope of its receiver type...
		owner_scope_id = c.facts.scope_id_of_outside_method(key, c.types_reg.ident(c.types_reg.with_refs(def_type, 0)), ident)
		if owner_scope_id == '' {
			owner_scope_id = c.prim_method_fallback_owner(def_type, ident)
		}
		if owner_scope_id == '' {
			return false
		}
	}
	method_scope_id := c.facts.intern('${owner_scope_id}.${ident}'@(c.allocator))
	c.facts.set_access(code_ast.scope_id, id, facts.Access{
		kind:            .method
		parent_scope_id: expr.data.ident.scope_id
		target_scope_id: method_scope_id
		contrib:         facts.Usage{
			references: 1
		}
		type_scope_id:   scope_id
		method_scope_id: method_scope_id
	}, c.allocator)
	return true
}

// prim_method_fallback_owner returns the scope of the builtin method `ident` an integer primitive
// `recv` receiver falls back to (`global.u8`, then `global.int`), '' if there is none.
// both backends fall back the same way if the exact `<prim>.<method>` is missing
// NOTE: port: a deliberate port semantic (`docs/MISSING.md`), the host rejects the call
fn (c &Cat) prim_method_fallback_owner(recv types.TypeId, ident string) string {
	rec := c.types_reg.get(c.types_reg.with_refs(recv, 0))
	if rec.kind != .primitive {
		return ''
	}
	prim := rec.data.prim.prim
	if !types.prim_is_integer(prim) && prim != .untyped_int && prim != .untyped_rune {
		return ''
	}
	for _, owner in [2]string{'global.u8', 'global.int'} {
		r := c.facts.find_in_scope(ident, owner)
		if r.found() && c.facts.object_at(r.si, r.oi).kind == .fn_obj {
			return owner
		}
	}
	return ''
}

// record_call records a `CallExpr`.
fn (c &Cat) record_call(code_ast &ast.Ast, id ast.ExprId, expr ast.Expr, contrib facts.Usage) {
	callee := code_ast.expr(expr.data.call.left)
	key := expr.data.call.scope_id
	match callee.kind {
		.ident {
			r := c.facts.find_object(callee.data.ident.value, key, skip_type_scopes: true)
			if r.found() {
				obj := c.facts.object_at(r.si, r.oi)
				if obj.kind == .fn_obj {
					target := c.facts.intern('${c.facts.scopes[r.si].name}.${callee.data.ident.value}'@(c.allocator))
					c.facts.set_access(code_ast.scope_id, id, facts.Access{
						kind:            .fn_call
						parent_scope_id: expr.data.call.scope_id
						target_scope_id: target
						contrib:         contrib
					}, c.allocator)
				} else if obj.kind == .type_obj {
					tkind := c.types_reg.kind_of(c.facts.resolve_type(obj.tid, key, ptr: false))
					if tkind == .struct_type || tkind == .union_type {
						kind := if tkind == .union_type { 'union' } else { 'struct' }
						c.error_type(code_ast, '`${callee.data.ident.value}(...)` is not a cast, `${callee.data.ident.value}` is a ${kind} type'@error,
							pos:     callee.pos
							details: w.Details{
								text: 'use `&${callee.data.ident.value}(<ptr>)` to reinterpret a pointer, or `${callee.data.ident.value}{...}` to construct a value'@error
							}
						)
					}
				}
			}
		}
		.member {
			c.record_call_member(code_ast, id, expr, callee, key, contrib)
		}
		.fn_expr {
			r := c.facts.find_object(code_ast.fn_data(callee).value, key)
			if r.found() && c.facts.object_at(r.si, r.oi).kind == .fn_obj {
				target := c.facts.intern('${c.facts.scopes[r.si].name}.${code_ast.fn_data(callee).value}'@(c.allocator))
				c.facts.set_access(code_ast.scope_id, id, facts.Access{
					kind:            .fn_call
					parent_scope_id: expr.data.call.scope_id
					target_scope_id: target
					contrib:         facts.Usage{
						references: 1
					}
				}, c.allocator)
			}
		}
		.call, .group, .index {}
		.mark {
			if callee.data.mark.mark_kind != .deleted {
				panic('${@code.file}:${@code.line} unexpected callee mark ${callee.data.mark.mark_kind}')
			}
		}
		else {
			panic('${@code.file}:${@code.line} unexpected callee ${ast.expr_type_name(callee.kind)}')
		}
	}
}

// check_field_call checks if a field is called as a method.
fn (c &Cat) check_field_call(code_ast &ast.Ast, callee_id ast.ExprId, key string) {
	field_type := c.infer.infer_type_from_expr(code_ast, key, callee_id) or { return }
	if !c.types_reg.is_value_type(c.facts.resolve_type(field_type, key, alias: true)) {
		return
	}
	callee := code_ast.expr(callee_id)
	left_type := c.infer.infer_type_from_expr(code_ast, key, callee.data.ident.left) or { return }
	left := c.facts.resolve_type(left_type, key)
	type_scope_id := c.facts.scope_id_of(left, key)
	if type_scope_id != '' && c.facts.find_in_scope(callee.data.ident.value, type_scope_id).found() {
		// the checker reports the method shadowing the field
		return
	}
	code_ast.errors << w.make_error(.cat, '`${callee.data.ident.value}` is a field of ${c.member_type_name(left, key)}, not a method',
		pos:     callee.pos
		details: w.Details{
			text: 'remove the `()` to access the field'
		}
	)
}

fn (c &Cat) record_call_member(code_ast &ast.Ast, id ast.ExprId, expr ast.Expr, callee ast.Expr, key string, contrib facts.Usage) {
	if callee.data.ident.value == w.c_str_method {
		left_type := c.infer.infer_type_from_expr(code_ast, key, callee.data.ident.left) or { 0 }
		if left_type > 0 {
			resolved := c.facts.resolve_type(left_type, key, ptr: false, alias: true)
			if !c.types_reg.is_ref(resolved) && !c.types_reg.is_ref(left_type)
				&& c.types_reg.kind_of(c.types_reg.unwrap_alias(resolved)) == .string_type {
				// NOTE: `fn (it string) str(...)` is not allowed since it shadows the `string.str` *field*. Calling `str()` on a `string` is an error.
				code_ast.errors << w.make_error(.cat, '`string` has no `${w.c_str_method}()` method, a `string` needs no string conversion',
					pos:     callee.pos
					details: w.Details{
						text: 'use `.clone(<allocator>)` if you need a copy of the string'
					}
				)
				return
			}
		}
	}
	if mem_access := c.facts.access_table.access_of(code_ast.scope_id, expr.data.call.left) {
		if mem_access.kind == .method {
			c.facts.set_access(code_ast.scope_id, id, facts.Access{
				kind:            .fn_call
				parent_scope_id: expr.data.call.scope_id
				target_scope_id: mem_access.method_scope_id
				contrib:         contrib
			}, c.allocator)
		}
		if mem_access.kind == .field {
			c.check_field_call(code_ast, expr.data.call.left, key)
		}
		// .field / .enum_value is currently skipped
		return
	}
	callee_left := code_ast.expr(callee.data.ident.left)
	match callee_left.kind {
		.ident {
			ident_left := callee_left.data.ident.value
			mk := c.module_body_index(ident_left, key)
			if mk != '' {
				// Module call `mod.f(...)`
				module_id := c.facts.intern('${w.c_global_ident}.${c.facts.modules[mk].alias_name}'@(c.allocator))
				if c.facts.find_fn_tid(callee.data.ident.value, module_id) > 0 {
					target := c.facts.intern('${module_id}.${callee.data.ident.value}'@(c.allocator))
					c.facts.set_access(code_ast.scope_id, id, facts.Access{
						kind:            .fn_call
						parent_scope_id: expr.data.call.scope_id
						target_scope_id: target
						contrib:         contrib
					}, c.allocator)
				}
				return
			}
			v := c.facts.find_var(ident_left, key)
			if v > 0 {
				resolved := c.facts.resolve_type(v, key)
				ref_kept := c.facts.resolve_type(v, key, ptr: false)
				if c.types_reg.is_ref(ref_kept) {
					bkind := c.types_reg.kind_of(c.types_reg.with_refs(ref_kept, 0))
					if bkind == .primitive || bkind == .void_type {
						resolved = ref_kept
					}
				}
				if c.types_reg.kind_of(resolved) == .alias_type && !c.types_reg.is_ref(resolved) {
					if info := c.facts.resolve_member(resolved, callee.data.ident.value, key) {
						if info.kind == .method {
							c.facts.set_access(code_ast.scope_id, id, facts.Access{
								kind:            .fn_call
								parent_scope_id: expr.data.call.scope_id
								target_scope_id: info.method_scope_id
								contrib:         contrib
							}, c.allocator)
							return
						}
					}
					unwrapped := c.facts.resolve_type(resolved, key, alias: true)
					if c.types_reg.kind_of(unwrapped) == .alias_type {
						panic('(${@code.file}:${@code.line}) unexpected code path for alias')
					}
					c.record_call_builtin(code_ast.scope_id, id, expr.data.call.scope_id, unwrapped, key, callee.data.ident.value, contrib)
					return
				}
				c.record_call_builtin(code_ast.scope_id, id, expr.data.call.scope_id, resolved, key, callee.data.ident.value, contrib)
			}
		}
		.context_expr {
			// `context.method()`
			r := c.facts.find_object(w.c_builtin_context_ident, key)
			if r.found() && c.facts.object_at(r.si, r.oi).kind == .type_obj {
				target := c.facts.intern('${c.facts.scopes[r.si].name}.${w.c_builtin_context_ident}.${callee.data.ident.value}'@(c.allocator))
				c.facts.set_access(code_ast.scope_id, id, facts.Access{
					kind:            .fn_call
					parent_scope_id: expr.data.call.scope_id
					target_scope_id: target
					contrib:         contrib
				}, c.allocator)
			}
		}
		.basic_lit {
			lit_type := c.infer_type(code_ast, callee.data.ident.left) or { return }
			c.record_call_builtin(code_ast.scope_id, id, expr.data.call.scope_id, c.types_reg.default_type(lit_type), key, callee.data.ident.value, contrib)
		}
		.call, .member, .index, .group, .cast_expr {
			// `<expr>.method()` where the receiver is a call result (`f(...).method()`), a field,
			// an index, a group or a cast.
			recv_type := c.infer.infer_type_from_expr(code_ast, key, callee.data.ident.left) or { return }
			resolved := c.facts.resolve_type(recv_type, key)
			rkind := c.types_reg.kind_of(resolved)
			if rkind == .alias_type {
				if info := c.facts.resolve_member(resolved, callee.data.ident.value, key) {
					if info.kind == .method {
						c.facts.set_access(code_ast.scope_id, id, facts.Access{
							kind:            .fn_call
							parent_scope_id: expr.data.call.scope_id
							target_scope_id: info.method_scope_id
							contrib:         contrib
						}, c.allocator)
						return
					}
				}
				unwrapped := c.facts.resolve_type(resolved, key, alias: true)
				c.record_call_builtin(code_ast.scope_id, id, expr.data.call.scope_id, unwrapped, key, callee.data.ident.value, contrib)
			} else if rkind == .struct_type || rkind == .union_type || rkind == .enum_type {
				rident := c.types_reg.bare_ident(resolved)
				type_scope := if rkind == .enum_type { c.types_reg.get(resolved).data.en.scope_id } else { c.types_reg.get(resolved).data.st.scope_id }
				// NOTE: the host looks the type up by ident (`module_scopes: true`), the port's
				// resolved record carries its declaring scope
				if type_scope != '' {
					target := c.facts.intern('${type_scope}.${rident}.${callee.data.ident.value}'@(c.allocator))
					c.facts.set_access(code_ast.scope_id, id, facts.Access{
						kind:            .fn_call
						parent_scope_id: expr.data.call.scope_id
						target_scope_id: target
						contrib:         contrib
					}, c.allocator)
				}
			} else {
				c.record_call_builtin(code_ast.scope_id, id, expr.data.call.scope_id, resolved, key, callee.data.ident.value, contrib)
			}
		}
		else {}
	}
}

// record_call_builtin handles method calls whose receiver is a builtin type.
fn (c &Cat) record_call_builtin(ast_scope_id string, id ast.ExprId, parent_scope_id string, resolved types.TypeId, key string, callee_ident string, contrib facts.Usage) {
	rec := c.types_reg.get(resolved)
	if rec.kind == .primitive && rec.refs == 0 {
		if !types.prim_is_typed(rec.data.prim.prim) {
			return
		}
		prim_scope := '${w.c_global_ident}.${c.types_reg.ident(resolved)}' // scratch
		exact := c.facts.find_in_scope(callee_ident, prim_scope).found()
		context.@allocator.free(prim_scope.str)
		fallback := if exact { '' } else { c.prim_method_fallback_owner(resolved, callee_ident) }
		target := if fallback != '' {
			c.facts.intern('${fallback}.${callee_ident}'@(c.allocator))
		} else {
			c.facts.intern('${w.c_global_ident}.${c.types_reg.ident(resolved)}.${callee_ident}'@(c.allocator))
		}
		c.facts.set_access(ast_scope_id, id, facts.Access{
			kind:            .fn_call
			parent_scope_id: parent_scope_id
			target_scope_id: target
			contrib:         contrib
		}, c.allocator)
		return
	}
	if rec.refs > 0 {
		bkind := c.types_reg.kind_of(c.types_reg.with_refs(resolved, 0))
		if bkind == .primitive || bkind == .void_type {
			target := c.facts.intern('${w.c_global_ident}.${c.types_reg.ident(resolved)}.${callee_ident}'@(c.allocator))
			c.facts.set_access(ast_scope_id, id, facts.Access{
				kind:            .fn_call
				parent_scope_id: parent_scope_id
				target_scope_id: target
				contrib:         contrib
			}, c.allocator)
			return
		}
	}
	if rec.kind == .array || rec.kind == .fixed_array {
		method_scope_id := c.infer.array_method_scope_id(resolved, key, callee_ident)
		if method_scope_id != '' {
			c.facts.set_access(ast_scope_id, id, facts.Access{
				kind:            .fn_call
				parent_scope_id: parent_scope_id
				target_scope_id: method_scope_id
				contrib:         contrib
			}, c.allocator)
			return
		}
		if rec.kind == .fixed_array {
			return
		}
	}
	if rec.kind == .map_type {
		method_scope_id := c.facts.scope_id_of_user_map_method(key, c.infer.concrete_container_ident(resolved, key), callee_ident)
		if method_scope_id != '' {
			c.facts.set_access(ast_scope_id, id, facts.Access{
				kind:            .fn_call
				parent_scope_id: parent_scope_id
				target_scope_id: method_scope_id
				contrib:         contrib
			}, c.allocator)
			return
		}
	}
	builtin_ident := match rec.kind {
		.array { w.c_builtin_array_ident }
		.map_type { w.c_builtin_map_ident }
		.string_type { w.c_builtin_string_ident }
		.rune_type { w.c_builtin_rune_ident }
		else { return }
	}
	r := c.facts.find_object(builtin_ident, w.c_global_ident)
	if r.found() && c.facts.object_at(r.si, r.oi).kind == .type_obj {
		method_scope := '${c.facts.scopes[r.si].name}.${builtin_ident}' // scratch
		found := c.facts.find_in_scope(callee_ident, method_scope).found()
		context.@allocator.free(method_scope.str)
		if !found {
			return
		}
		target := c.facts.intern('${c.facts.scopes[r.si].name}.${builtin_ident}.${callee_ident}'@(c.allocator))
		c.facts.set_access(ast_scope_id, id, facts.Access{
			kind:            .fn_call
			parent_scope_id: parent_scope_id
			target_scope_id: target
			contrib:         contrib
		}, c.allocator)
	}
}

fn (c &Cat) record_ref_ident(ast_scope_id string, id ast.ExprId, expr ast.Expr) {
	key := expr.data.ident.scope_id
	r := c.facts.find_object(expr.data.ident.value, key)
	if !r.found() {
		return
	}
	obj := c.facts.object_at(r.si, r.oi)
	scope_name := c.facts.scopes[r.si].name
	if obj.kind == .fn_obj {
		target := c.facts.intern('${scope_name}.${expr.data.ident.value}'@(c.allocator))
		c.facts.set_access(ast_scope_id, id, facts.Access{
			kind:            .fn_ref
			parent_scope_id: expr.data.ident.scope_id
			target_scope_id: target
			contrib:         facts.Usage{
				references: 1
			}
		}, c.allocator)
		return
	}
	if obj.kind == .type_obj {
		return
	}
	if scope_name !in c.const_scopes {
		return
	}
	target := c.facts.intern('${scope_name}.${expr.data.ident.value}'@(c.allocator))
	if target in c.const_keys {
		c.facts.set_access(ast_scope_id, id, facts.Access{
			kind:            .const_ref
			parent_scope_id: expr.data.ident.scope_id
			target_scope_id: target
			contrib:         facts.Usage{
				references: 1
			}
		}, c.allocator)
	}
}

fn (c &Cat) collect_const_keys(code_ast &ast.Ast, body []ast.StmtId) {
	for _, stmt_id in body {
		st := code_ast.stmt(stmt_id)
		if st.kind == .decl {
			value := code_ast.expr(st.data.decl.value)
			module_call := value.kind == .call && code_ast.kind == .module && st.data.decl.hints.has(.const)
			if value.kind == .basic_lit || value.kind == .array_init || module_call {
				c.const_keys[c.facts.intern('${st.data.decl.scope_id}.${st.data.decl.ident}'@(c.allocator))] = true
				c.const_scopes[st.data.decl.scope_id] = true
			}
		}
	}
}

// module_body_index returns the `facts.modules` key of merged module `ident`, or ''
// if the ident is not a module alias (or a variable shadows it).
fn (c &Cat) module_body_index(ident string, scope_id string) string {
	if ident == '' {
		return ''
	}
	if c.checker_state.lexical_has(ident) {
		return ''
	}
	return c.facts.module_key_of(ident, scope_id) or { '' }
}

// module_symbol_access returns `true` if (top level) `ident` in the module is `pub` and can be accessed from
// another module, `false` otherwise.
fn (c &Cat) module_symbol_access(module_ast &ast.Ast, ident string) bool {
	c.scan_module_access(module_ast)
	key := '${module_ast.scope_id}.${ident}' // scratch
	defer {
		context.@allocator.free(key.str)
	}
	if key !in c.decls.pub_decls {
		return true
	}
	if c.decls.pub_decls[key] {
		return true
	}
	return key in c.decls.alias_exposed
}

// is_module_top_level_decl returns `true` if `ident` is a top level declaration in `module_ast`.
fn (c &Cat) is_module_top_level_decl(module_ast &ast.Ast, ident string) bool {
	c.scan_module_access(module_ast)
	key := '${module_ast.scope_id}.${ident}' // scratch
	found := key in c.decls.pub_decls
	context.@allocator.free(key.str)
	return found
}

// ident_is_object returns `true` if `ident` resolves to a type object from `scope_id`.
@[inline]
fn (c &Cat) ident_is_object(ident string, scope_id string) bool {
	return c.facts.find_object(ident, scope_id).found()
}

// scan_module_access caches the (`pub`) access modifier of all top-level declarations in `module_ast`.
fn (c &Cat) scan_module_access(module_ast &ast.Ast) {
	mod_scope := module_ast.scope_id
	if mod_scope in c.decls.pub_scanned {
		return
	}
	c.mi_set_pub_scanned(mod_scope)
	for _, stmt_id in module_ast.body {
		c.scan_access_modifiers(module_ast, stmt_id, mod_scope)
	}
	// the polymorphic templates are out of the body (`collect_poly_templates`)
	for _, tmpl in c.decls.poly_templates {
		if tmpl.scope_id == mod_scope && !tmpl.is_method {
			c.mi_set_pub_decl(c.facts.intern('${mod_scope}.${tmpl.ident}'@(c.allocator)), tmpl.is_pub)
		}
	}
	for _, pt in c.decls.poly_types {
		if pt.scope_id == mod_scope {
			c.mi_set_pub_decl(c.facts.intern('${mod_scope}.${pt.ident}'@(c.allocator)), pt.is_pub)
		}
	}
}

fn (c &Cat) scan_access_modifiers(module_ast &ast.Ast, stmt_id ast.StmtId, mod_scope string) {
	st := module_ast.stmt(stmt_id)
	match st.kind {
		.decl {
			val := module_ast.expr(st.data.decl.value)
			if val.kind == .fn_expr && module_ast.fn_data(val).is_method {
				return
			}
			// `$foreign` symbols are /should never be exported. They must be wrapped in a W function
			c.mi_set_pub_decl(c.facts.intern('${mod_scope}.${st.data.decl.ident}'@(c.allocator)), st.data.decl.foreign_lib == '' && st.data.decl.is_pub)
		}
		.struct_decl {
			c.mi_set_pub_decl(c.facts.intern('${mod_scope}.${module_ast.struct_decl_data(st).ident}'@(c.allocator)), module_ast.struct_decl_data(st).is_pub)
			if module_ast.struct_decl_data(st).attributes.has(w.c_attr_foreign) {
				c.mi_set_alias_exposable(c.facts.intern('${mod_scope}.${module_ast.struct_decl_data(st).ident}'@(c.allocator)))
			}
		}
		.enum_decl {
			c.mi_set_pub_decl(c.facts.intern('${mod_scope}.${module_ast.enum_decl_data(st).ident}'@(c.allocator)), module_ast.enum_decl_data(st).is_pub)
			if module_ast.enum_decl_data(st).attributes.has(w.c_attr_foreign) {
				c.mi_set_alias_exposable(c.facts.intern('${mod_scope}.${module_ast.enum_decl_data(st).ident}'@(c.allocator)))
			}
		}
		.alias_decl {
			c.mi_set_pub_decl(c.facts.intern('${mod_scope}.${st.data.alias_decl.ident}'@(c.allocator)), st.data.alias_decl.is_pub)
			if st.data.alias_decl.is_pub {
				target := c.facts.intern('${mod_scope}.${c.types_reg.bare_ident(st.data.alias_decl.target_tid)}'@(c.allocator))
				if target !in c.decls.alias_exposed {
					c.mi_set_alias_exposed(target, st.data.alias_decl.ident)
				}
			}
		}
		.comptime_stmt {
			if st.data.ct.ct_ident == .if && st.data.ct.stmt_body != ast.c_nothing {
				body := module_ast.stmt(st.data.ct.stmt_body)
				if body.kind == .expr_stmt {
					e := module_ast.expr(body.data.es.expr)
					if e.kind == .if_expr {
						c.scan_access_modifiers(module_ast, e.data.if.body, mod_scope)
						for _, ei in e.data.if.elseif {
							c.scan_access_modifiers(module_ast, ei.body, mod_scope)
						}
						if e.data.if.else_id != ast.c_nothing {
							c.scan_access_modifiers(module_ast, e.data.if.else_id, mod_scope)
						}
					}
				}
				return
			}
			if st.data.ct.stmt_body != ast.c_nothing {
				c.scan_access_modifiers(module_ast, st.data.ct.stmt_body, mod_scope)
			}
		}
		.block {
			for _, sid in st.data.block.body {
				c.scan_access_modifiers(module_ast, sid, mod_scope)
			}
		}
		else {}
	}
}

// expr_scope_id returns the scope `id` is used in, or `none`.
// NOTE: the port answers for `.enum_value` and `.string_inter` too, its `gen_str`/`checker`
// call sites need the scope of those (the host's arms are ident/call/member, infix, prefix,
// group/cast and index).
fn (c &Cat) expr_scope_id(code_ast &ast.Ast, id ast.ExprId) ?string {
	if id == ast.c_nothing {
		return none
	}
	e := code_ast.expr(id)
	if e.kind == .ident || e.kind == .member || e.kind == .enum_value {
		if e.data.ident.scope_id == '' {
			return none
		}
		return e.data.ident.scope_id
	}
	if e.kind == .call {
		if e.data.call.scope_id == '' {
			return none
		}
		return e.data.call.scope_id
	}
	if e.kind == .string_inter {
		if code_ast.sinter_data(e).scope_id == '' {
			return none
		}
		return code_ast.sinter_data(e).scope_id
	}
	if e.kind == .infix || e.kind == .assign {
		left := c.expr_scope_id(code_ast, e.data.infix.left) or { '' }
		if left != '' {
			return left
		}
		return c.expr_scope_id(code_ast, e.data.infix.right)
	}
	if e.kind == .prefix {
		return c.expr_scope_id(code_ast, e.data.prefix.right)
	}
	if e.kind == .group || e.kind == .cast_expr {
		return c.expr_scope_id(code_ast, e.data.group.left)
	}
	if e.kind == .index {
		return c.expr_scope_id(code_ast, e.data.index.left)
	}
	return none
}
