// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.facts
$import w.types

$if @d.time_cat || @d.time_all {
	$import time
}

c_max_bake_passes :: 100
c_max_bake_instances :: 512

// PolyTemplate is one extracted polymorphic fn declaration.
pub struct PolyTemplate {
	ident       string
	scope_id    string // defining scope of the DeclStmt (e.g. `global`, `global.mem`)
	origin_id   string // the scope of the tree declaring the template (the host's `origin_id`)
	body_index  int // (top-level) body index template had (baked copies replace these)
	is_pub      bool
	is_method   bool
	demands_str bool // a baked body stringifies a `$typeof` value (needs `TypeInfo.str()`)
	src         &ast.Ast = nil // private AST holding the copied template subtree
	decl_id     ast.StmtId // the DeclStmt inside `src`
	baked       #[string]string // bind key -> mangled ident (instantiation cache)
}

enum BakeErrorKind {
	none
	body
	modify_reject
	modify_eval
}

// BakeError represents a failed poly bake
struct BakeError {
	kind    BakeErrorKind
	fqi     string // template fqi e.g. "global.flag.to_struct"
	mangled string // baked instance ident e.g. "to_struct_int"
	msg     string // error (or collected `$error`) text
	pos     w.Pos
}

fn (e BakeError) text() string {
	return match e.kind {
		.none {
			''
		}
		.body {
			e.msg
		}
		.modify_reject {
			msg := if e.msg != '' { e.msg } else { 'type input rejected by `\$modify`' }
			'`\$modify` of polymorphic function "${e.fqi}" rejected type input: ${msg}'@error
		}
		.modify_eval {
			'`\$modify` of "${e.fqi}" failed to evaluate: ${e.msg}'@error
		}
	}
}

// PendingModify represents a `$modify` block pending evaluation after a bake pass.
struct PendingModify {
	ast_alias   string // module key "owner" ('' = the finalized AST)
	modify_body ast.StmtId
	error_msg   string
	err         BakeError
}

struct BakeInstantiateRetRes {
	modify_id  ast.StmtId
	body_error BakeError
}

// collect_poly_idents appends the distinct `$T` parameter names inside `tid` to `idents`.
fn (c &Cat) collect_poly_idents(tid types.TypeId, idents []string) []string {
	if tid <= 0 {
		return idents
	}
	out := idents
	rec := c.types_reg.get(tid)
	if rec.kind == .poly_param {
		for _, x in out {
			if x == rec.data.named.ident {
				return out
			}
		}
		out << rec.data.named.ident
		return out
	}
	if rec.kind == .array || rec.kind == .option || rec.kind == .result {
		return c.collect_poly_idents(rec.data.wrap.value_type, out)
	}
	if rec.kind == .fixed_array {
		return c.collect_poly_idents(rec.data.fa.value_type, out)
	}
	if rec.kind == .map_type {
		out = c.collect_poly_idents(rec.data.mp.key_type, out)
		return c.collect_poly_idents(rec.data.mp.value_type, out)
	}
	if rec.kind == .tref || rec.kind == .deferred {
		for _, pa in rec.data.named.poly_args {
			out = c.collect_poly_idents(pa, out)
		}
		return out
	}
	if rec.kind == .fn_type {
		for _, p in rec.data.fnt.params {
			out = c.collect_poly_idents(p.tid, out)
		}
		return c.collect_poly_idents(rec.data.fnt.return_type, out)
	}
	return out
}

// sig_poly_idents returns the distinct `$T` param names of `fe`'s signature, in
// declaration order (parameters first, then the return type) - the host's
// `bake_poly_param_order`.
fn (c &Cat) sig_poly_idents(fd &ast.FnExprData) []string {
	idents := []string{cap: 4, @allocator: c.allocator}
	for _, pp in fd.poly_params {
		idents << pp.ident
	}
	for _, prm in fd.params {
		idents = c.collect_poly_idents(prm.tid, idents)
	}
	return c.collect_poly_idents(fd.return_tid, idents)
}

// poly_receiver_ident returns the receiver ident a method template registers under, or
// `none` for a `$T` receiver (the host's `poly_receiver_ident`).
fn (c &Cat) poly_receiver_ident(tid types.TypeId) ?string {
	base := c.types_reg.with_refs(tid, 0)
	rec := c.types_reg.get(base)
	if rec.kind == .poly_param {
		return none
	}
	if rec.kind == .array || rec.kind == .fixed_array {
		inner := if rec.kind == .array {
			rec.data.wrap.value_type
		} else {
			rec.data.fa.value_type
		}
		if elem := c.poly_receiver_ident(inner) {
			return c.facts.intern('[]${elem}'@(c.allocator))
		}
		return none
	}
	return c.types_reg.bare_ident(base)
}

// poly_template_method_fqi returns the fqi a method template registers under.
fn (c &Cat) poly_template_method_fqi(fd &ast.FnExprData, scope_id string) string {
	recv_ident := c.poly_receiver_ident(fd.params[0].tid) or { '$' }
	return c.facts.intern('${scope_id}.${recv_ident}.${fd.value}'@(c.allocator))
}

// bake_call_receiver_ident returns the template ident a receiver type's method templates
// probe under (baked instance resolves to its template's ident).
fn (c &Cat) bake_call_receiver_ident(tid types.TypeId) string {
	base := c.types_reg.with_refs(tid, 0)
	rec := c.types_reg.get(base)
	if rec.kind == .array || rec.kind == .fixed_array {
		inner := if rec.kind == .array {
			rec.data.wrap.value_type
		} else {
			rec.data.fa.value_type
		}
		return c.facts.intern('[]${c.bake_call_receiver_ident(inner)}'@(c.allocator))
	}
	ident := c.types_reg.bare_ident(base)
	if inst := c.decls.poly_instances[ident] {
		return inst.template_ident
	}
	return ident
}

// collect_poly_templates extracts every top-level polymorphic fn/type declaration of `code_ast`
// into `c.decls.poly_templates`/`c.decls.poly_types` and removes the original decls from its body. Safe to
// call repeatedly: extracted decls are gone from the body.
fn (c &Cat) collect_poly_templates(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat collect_poly_templates took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	body := code_ast.body
	new_body := []ast.StmtId{cap: body.len, @allocator: code_ast.allocator}
	extracted := false
	for _, sid in body {
		st := code_ast.stmt(sid)
		is_template := false
		if st.kind == .decl && st.data.decl.value != ast.c_nothing {
			ve := code_ast.expr(st.data.decl.value)
			if ve.kind == .fn_expr && c.fn_expr_is_poly_template(code_ast.fn_data(ve)) {
				is_template = true
				extracted = true
				fqi := if code_ast.fn_data(ve).is_method && code_ast.fn_data(ve).params.len > 0 {
					c.poly_template_method_fqi(code_ast.fn_data(ve), st.data.decl.scope_id)
				} else {
					c.facts.intern('${st.data.decl.scope_id}.${st.data.decl.ident}'@(c.allocator))
				}
				if fqi in c.decls.poly_templates {
					c.cat_error(code_ast, 'polymorphic function "${st.data.decl.ident}" is declared more than once'@error, st.pos)
					continue
				}
				t_ast := ast.new_ast(c.allocator)
				t_ast.scope_id = code_ast.scope_id
				decl_id := t_ast.copy_stmt_from(code_ast, sid)
				template := &PolyTemplate{
					ident:       st.data.decl.ident
					scope_id:    st.data.decl.scope_id
					origin_id:   code_ast.scope_id
					body_index:  new_body.len
					is_pub:      st.data.decl.is_pub
					is_method:   code_ast.fn_data(ve).is_method
					demands_str: c.template_demands_typeinfo_str(t_ast)
					src:         t_ast
					decl_id:     decl_id
					baked:       #[string]string{@allocator: c.allocator}
					@allocator:  c.allocator
				}
				c.mi_add_poly_template(fqi, template, st.data.decl.ident, code_ast.fn_data(ve).value, code_ast.fn_data(ve).is_method)
				c.comptime_delete_stmt(code_ast, sid)
			}
		} else if st.kind == .struct_decl && code_ast.struct_decl_data(st).poly_params.len > 0 {
			is_template = true
			extracted = true
			c.extract_poly_type(code_ast, sid, code_ast.struct_decl_data(st).ident, code_ast.struct_decl_data(st).scope_id, code_ast.struct_decl_data(st).is_pub, code_ast.struct_decl_data(st).is_union, false, new_body.len, st.pos)
		} else if st.kind == .enum_decl && code_ast.enum_decl_data(st).poly_params.len > 0 {
			is_template = true
			extracted = true
			c.extract_poly_type(code_ast, sid, code_ast.enum_decl_data(st).ident, code_ast.enum_decl_data(st).scope_id, code_ast.enum_decl_data(st).is_pub, false, true, new_body.len, st.pos)
		}
		if !is_template {
			new_body << sid
		}
	}
	if !extracted {
		new_body.free()
		return
	}
	body.free()
	code_ast.body = new_body
}

// bake_defer defers call site whose argument type is not resolved yet
fn (c &Cat) bake_defer(pos w.Pos, msg string) {
	if c.bake_deferrals == 0 {
		c.bake_deferred_error = c.facts.intern(msg.clone(c.allocator))
		c.bake_deferred_pos = pos
	}
	c.bake_deferrals++
}

// bake_poly_calls is the CAT poly-bake driver: it locates *calls* to polymorphic templates,
// "bakes" a concrete copy per type and rewrites each call site (and every `Box.<int>`-style
// polymorphic type reference), to a fixpoint - baked bodies may introduce further poly calls.
pub fn (c &Cat) bake_poly_calls(code_ast &ast.Ast) bool {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat bake_poly_calls took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	if c.decls.poly_templates.len == 0 && c.decls.poly_types.len == 0 {
		return false
	}
	baked_any := false
	pending := []PendingModify{@allocator: c.allocator}
	defer {
		pending.free()
	}
	passes := 0
	for {
		passes++
		c.bake_deferrals = 0
		if passes > c_max_bake_passes {
			c.cat_error(code_ast, 'polymorphic instantiation did not settle after ${c_max_bake_passes} passes, a template is likely instantiating itself. For example via `fn x(a \$T) { x([a]) }`'@error, w.Pos{})
			return false
		}
		changed := false
		if c.bake_poly_types(code_ast) {
			changed = true
			c.resolve_types_in(code_ast, code_ast.body, code_ast.scope_id)
			c.inject_method_receivers(code_ast, code_ast.body)
			c.fill_union_or_struct_init_defaults(code_ast)
		}
		if code_ast.has_errors() {
			return false
		}
		calls_baked := c.bake_call_sites(code_ast, pending)
		if code_ast.has_errors() {
			return false
		}
		if calls_baked {
			changed = true
			c.resolve_types_in(code_ast, code_ast.body, code_ast.scope_id)
			c.inject_method_receivers(code_ast, code_ast.body)
			c.fill_union_or_struct_init_defaults(code_ast)
		}
		// module instances is baked into their own module AST
		// NOTE: comptime (`$run`) bakes leave call sites *inside* module bodies for the *runtime* bake...
		if code_ast.kind == .program && (!c.bake_comptime || c.bake_module_pending) {
			mod_aliases := c.facts.module_aliases(c.allocator)
			for _, mk in mod_aliases {
				if c.bake_module_call_sites(code_ast, mk, pending) {
					changed = true
				}
				if code_ast.has_errors() {
					mod_aliases.free()
					return false
				}
			}
			mod_aliases.free()
		}
		if !changed {
			if code_ast.kind == .program {
				c.bake_module_pending = false
			}
			if c.bake_deferrals > 0 && !c.bake_comptime {
				c.cat_error(code_ast, c.bake_deferred_error, c.bake_deferred_pos)
			}
			break
		}
		baked_any = true
	}
	for _, pm in pending {
		if pm.ast_alias != '' {
			// NOTE: Evaluate `$modify` on the *finalized* AST, not inside the module
			mod_ast := c.module_ast(pm.ast_alias)
			prog_modify := code_ast.copy_stmt_from(mod_ast, pm.modify_body)
			c.facts.stats.add(stats_stmt(code_ast, code_ast.stmt(prog_modify)))
			saved_stats := c.module_stats_push(pm.ast_alias)
			c.comptime_delete_stmt(mod_ast, pm.modify_body)
			c.module_stats_pop(pm.ast_alias, saved_stats)
			c.bake_eval_modify(code_ast, PendingModify{
				...pm
				ast_alias:   ''
				modify_body: prog_modify
			})
		} else {
			c.bake_eval_modify(code_ast, pm)
		}
		if code_ast.has_errors() {
			break
		}
	}
	return baked_any
}

// bake_call_sites bakes the polymorphic call sites of `code_ast` and returns `true` if any was.
// NOTE: port: the host's loop in `bake_poly_calls` / `bake_module_call_sites`
fn (c &Cat) bake_call_sites(code_ast &ast.Ast, pending []PendingModify) bool {
	baked := false
	// NOTE: pool grows during "baking" so new exprs (from baked bodies) are scanned too so templates calling templates *should*
	// resolve in the same pass...
	for i := ast.ExprId(1); i < code_ast.exprs.len; i++ {
		if code_ast.expr_kind(i) == .member && c.facts.code.has_chan {
			// `ch.len` / `ch.closed` / `ch.cap` need the (baked) `chan T` type of `ch`
			if c.rewrite_chan_member_at(code_ast, i, code_ast.expr(i)) {
				baked = true
			}
			continue
		}
		if code_ast.expr_kind(i) != .call {
			continue
		}
		e := code_ast.expr(i)
		if c.bake_call_site(code_ast, i, e, pending) {
			baked = true
		}
		if code_ast.has_errors() {
			return baked
		}
		// NOTE: *after* `bake_call_site` so `spawn poly_fn(x)` get a *baked* return type.
		if code_ast.expr_kind(i) != .call || !code_ast.expr_ref(i).data.call.is_spawn
			|| code_ast.expr_ref(i).data.call.thread_tid != 0 {
			continue
		}
		cur := code_ast.expr(i)
		spawn_typed := c.resolve_spawn_type_at(code_ast, i, cur) or {
			c.cat_error(code_ast, err.msg(), cur.pos)
			return baked
		}
		if spawn_typed {
			baked = true
		}
	}
	return baked
}

// bake_module_call_sites bakes the polymorphic call sites of merged module `mk`.
fn (c &Cat) bake_module_call_sites(code_ast &ast.Ast, mk string, pending []PendingModify) bool {
	// NOTE: swap stats
	saved_stats := c.module_stats_push(mk)
	mod_ast := c.module_ast(mk)
	saved_baking := c.baking_ast
	c.baking_ast = mod_ast
	defer {
		c.baking_ast = saved_baking
	}
	mod_baked := false
	if c.bake_poly_types(mod_ast) {
		mod_baked = true
		c.inject_method_receivers(mod_ast, mod_ast.body)
		c.fill_union_or_struct_init_defaults(mod_ast)
	}
	if !mod_ast.has_errors() && c.bake_call_sites(mod_ast, pending) {
		mod_baked = true
	}
	if mod_baked && !mod_ast.has_errors() {
		c.resolve_types_in(mod_ast, mod_ast.body, mod_ast.scope_id)
	}
	c.move_module_errors(mod_ast, code_ast)
	c.module_stats_pop(mk, saved_stats)
	return mod_baked
}

// bake_find_template returns the template fqi for `call`s callee, or `none`.
fn (c &Cat) bake_find_template(code_ast &ast.Ast, call ast.Expr) ?string {
	callee := code_ast.expr(call.data.call.left)
	if callee.kind == .ident {
		if callee.data.ident.value !in c.decls.poly_template_idents {
			return none
		}
		sid := if callee.data.ident.scope_id != '' {
			callee.data.ident.scope_id
		} else {
			call.data.call.scope_id
		}
		for {
			probe := '${sid}.${callee.data.ident.value}' // scratch
			if probe in c.decls.poly_templates {
				return c.bake_own_probe(probe)
			}
			context.@allocator.free(probe.str)
			if sid == '' {
				break
			}
			sid = facts.parent_scope_id(sid)
		}
	} else if callee.kind == .member {
		if callee.data.ident.value !in c.decls.poly_template_idents {
			return none
		}
		left := code_ast.expr(callee.data.ident.left)
		if left.kind == .ident {
			if module_ast := c.facts.module_ast_of(left.data.ident.value, left.data.ident.scope_id) {
				probe := '${module_ast.scope_id}.${callee.data.ident.value}' // scratch
				if probe in c.decls.poly_templates {
					return c.bake_own_probe(probe)
				}
				context.@allocator.free(probe.str)
			}
		}
		if !c.decls.has_method_poly_templates {
			return none
		}
		// method template `<expr>.<ident>()`
		recv_tid := c.bake_call_receiver_type(code_ast, call, callee)
		if recv_tid <= 0 || c.cat_tid_has_poly(recv_tid) {
			return none
		}
		recv_ident := c.bake_call_receiver_ident(recv_tid)
		if recv_scope := c.bake_receiver_scope(recv_tid, call.data.call.scope_id) {
			if fqi := c.bake_probe_method_template(code_ast, call, callee, recv_scope, recv_ident) {
				return fqi
			}
		}
		sid := call.data.call.scope_id
		for {
			if fqi := c.bake_probe_method_template(code_ast, call, callee, sid, recv_ident) {
				return fqi
			}
			if sid == '' {
				break
			}
			sid = facts.parent_scope_id(sid)
		}
		// `pub fn (r &$T) f()` declared in an imported module
		if !c.bake_receiver_takes_module_template(recv_tid, call.data.call.scope_id, callee.data.ident.value) {
			return none
		}
		for _, module in c.facts.modules {
			probe := '${module.code_ast.scope_id}.\$.${callee.data.ident.value}' // scratch
			if tmpl := c.decls.poly_templates[probe] {
				if tmpl.is_method && tmpl.is_pub && c.bake_receiver_matches(code_ast, call, probe) {
					return c.bake_own_probe(probe)
				}
			}
			context.@allocator.free(probe.str)
		}
	}
	return none
}

// bake_receiver_takes_module_template returns `true` if `recv_tid` is a struct or union with no `method`.
fn (c &Cat) bake_receiver_takes_module_template(recv_tid types.TypeId, scope_id string, method string) bool {
	base := c.facts.resolve_type(c.types_reg.with_refs(recv_tid, 0), scope_id, ptr: false, alias: true)
	rec := c.types_reg.get(base)
	if rec.kind != .struct_type && rec.kind != .union_type {
		return false
	}
	type_scope := '${rec.data.st.scope_id}.${rec.data.st.ident}' // scratch
	has_method := c.facts.find_in_scope(method, type_scope).found()
	context.@allocator.free(type_scope.str)
	return !has_method
}

fn (c &Cat) bake_probe_method_template(code_ast &ast.Ast, call ast.Expr, callee ast.Expr, scope_id string, recv_ident string) ?string {
	probe := '${scope_id}.${recv_ident}.${callee.data.ident.value}' // scratch
	if tmpl := c.decls.poly_templates[probe] {
		if tmpl.is_method && c.bake_receiver_matches(code_ast, call, probe) {
			return c.bake_own_probe(probe)
		}
	}
	context.@allocator.free(probe.str)
	dollar := '${scope_id}.\$.${callee.data.ident.value}' // scratch
	if tmpl := c.decls.poly_templates[dollar] {
		if tmpl.is_method && c.bake_receiver_matches(code_ast, call, dollar) {
			return c.bake_own_probe(dollar)
		}
	}
	context.@allocator.free(dollar.str)
	return none
}

// bake_own_probe returns the interned copy of scratch template key `probe` and frees `probe`.
fn (c &Cat) bake_own_probe(probe string) string {
	owned := c.facts.intern(probe.clone(c.allocator))
	context.@allocator.free(probe.str)
	return owned
}

// bake_call_receiver_type returns the receiver's concrete TypeId of a method call, or -1.
fn (c &Cat) bake_call_receiver_type(code_ast &ast.Ast, call ast.Expr, callee ast.Expr) types.TypeId {
	raw := c.infer.infer_type_from_expr(code_ast, call.data.call.scope_id, callee.data.ident.left) or { return -1 }
	return c.facts.resolve_type(raw, call.data.call.scope_id, ptr: false)
}

// bake_receiver_matches returns `true` if `call`'s receiver type binds the template's
// receiver parameter.
fn (c &Cat) bake_receiver_matches(code_ast &ast.Ast, call ast.Expr, fqi string) bool {
	tmpl := c.decls.poly_templates[fqi] or { return false }
	fe := tmpl.src.expr(tmpl.src.stmt(tmpl.decl_id).data.decl.value)
	if tmpl.src.fn_data(fe).params.len == 0 {
		return false
	}
	recv_param := tmpl.src.fn_data(fe).params[0].tid
	if !c.cat_tid_has_poly(recv_param) {
		return true
	}
	callee := code_ast.expr(call.data.call.left)
	recv_tid := c.bake_call_receiver_type(code_ast, call, callee)
	if recv_tid <= 0 {
		return true
	}
	binds := #[string]types.TypeId{@allocator: c.allocator}
	matched := c.bake_unify(recv_param, c.bake_concrete(recv_tid, call.data.call.scope_id), call.data.call.scope_id, binds)
	binds.free()
	return matched
}

// bake_receiver_scope returns the scope id where the type of the receiver is declared, otherwise `none`.
fn (c &Cat) bake_receiver_scope(recv_tid types.TypeId, scope_id string) ?string {
	// Array receiver (`fn (xs []Box.<$T>) f()`) is declared where its *element* type is...
	base := c.types_reg.with_refs(recv_tid, 0)
	rec := c.types_reg.get(base)
	if rec.kind == .array {
		return c.bake_receiver_scope(rec.data.wrap.value_type, scope_id)
	}
	if rec.kind == .fixed_array {
		return c.bake_receiver_scope(rec.data.fa.value_type, scope_id)
	}
	if rec.kind == .tref || rec.kind == .deferred {
		if inst := c.decls.poly_instances[rec.data.named.ident] {
			return inst.scope_id
		}
		if rec.data.named.scope_id != '' {
			return rec.data.named.scope_id
		}
		return none
	}
	if rec.kind == .struct_type || rec.kind == .union_type {
		if inst := c.decls.poly_instances[rec.data.st.ident] {
			return inst.scope_id
		}
		if rec.data.st.scope_id != '' {
			return rec.data.st.scope_id
		}
		return none
	}
	return none
}

// bake_concrete resolves `tid` to its typed form as "seen" from `scope_id`.
fn (c &Cat) bake_concrete(tid types.TypeId, scope_id string) types.TypeId {
	return c.bake_default_deep(c.facts.resolve_type(tid, scope_id, ptr: false))
}

// bake_default_deep returns `tid` with untyped primitives defaulted, inside containers too
// (`#[string]untyped int` binds `$T` as `#[string]int`), without unwrapping aliases.
fn (c &Cat) bake_default_deep(tid types.TypeId) types.TypeId {
	if tid <= 0 {
		return tid
	}
	rec := c.types_reg.get(tid)
	if rec.kind == .array {
		inner := c.bake_default_deep(rec.data.wrap.value_type)
		if inner == rec.data.wrap.value_type {
			return tid
		}
		return c.types_reg.with_refs(c.types_reg.add_array(inner), rec.refs)
	}
	if rec.kind == .fixed_array {
		inner := c.bake_default_deep(rec.data.fa.value_type)
		if inner == rec.data.fa.value_type {
			return tid
		}
		return c.types_reg.with_refs(c.types_reg.add_fixed_array(inner, rec.data.fa.len, rec.data.fa.len_expr), rec.refs)
	}
	if rec.kind == .map_type {
		k := c.bake_default_deep(rec.data.mp.key_type)
		v := c.bake_default_deep(rec.data.mp.value_type)
		if k == rec.data.mp.key_type && v == rec.data.mp.value_type {
			return tid
		}
		return c.types_reg.with_refs(c.types_reg.add_map(k, v), rec.refs)
	}
	return c.types_reg.default_type(tid)
}

// bake_register_binding_types registers the struct/union/enum types bound in `binds` (seen
// from `scope_id`) in the template scope `tmpl_scope_id`.
fn (c &Cat) bake_register_binding_types(binds #[string]types.TypeId, scope_id string, tmpl_scope_id string) {
	for _, bound in binds {
		c.bake_register_binding_type(bound, scope_id, tmpl_scope_id)
	}
}

fn (c &Cat) bake_register_binding_type(bound types.TypeId, scope_id string, tmpl_scope_id string) {
	base := c.facts.resolve_type(c.types_reg.with_refs(bound, 0), scope_id, ptr: false, alias: true)
	rec := c.types_reg.get(base)
	if rec.kind == .array {
		c.bake_register_binding_type(rec.data.wrap.value_type, scope_id, tmpl_scope_id)
		return
	}
	if rec.kind == .fixed_array {
		c.bake_register_binding_type(rec.data.fa.value_type, scope_id, tmpl_scope_id)
		return
	}
	if rec.kind == .map_type {
		c.bake_register_binding_type(rec.data.mp.key_type, scope_id, tmpl_scope_id)
		c.bake_register_binding_type(rec.data.mp.value_type, scope_id, tmpl_scope_id)
		return
	}
	if rec.kind != .struct_type && rec.kind != .union_type && rec.kind != .enum_type {
		return
	}
	ident := c.types_reg.bare_ident(base)
	if c.facts.find_in_scope(ident, tmpl_scope_id).found() {
		return
	}
	if !c.facts.insert(tmpl_scope_id, facts.ObjectRec{kind: .type_obj, ident: ident, tid: base}) {
		panic('(${@code.file}:${@code.line}) cannot register the bound type "${ident}" in "${tmpl_scope_id}"')
	}
}

// bake_call_site bakes and rewrites a single call to a polymorphic template.
// Returns `true` if it rewrote the call (errors are recorded on `code_ast.errors`).
fn (c &Cat) bake_call_site(code_ast &ast.Ast, call_id ast.ExprId, call ast.Expr, pending []PendingModify) bool {
	fqi := c.bake_find_template(code_ast, call) or { return false }
	tmpl := c.decls.poly_templates[fqi] or { return false }
	fe := tmpl.src.expr(tmpl.src.stmt(tmpl.decl_id).data.decl.value)
	scope_id := if call.data.call.scope_id != '' {
		call.data.call.scope_id
	} else {
		code_ast.scope_id
	}
	order := c.sig_poly_idents(tmpl.src.fn_data(fe))
	binds := #[string]types.TypeId{@allocator: c.allocator}
	defer {
		order.free()
		binds.free()
	}

	if call.data.call.poly_args.len > order.len {
		c.cat_error(code_ast, 'too many type arguments for polymorphic function "${tmpl.ident}": got ${call.data.call.poly_args.len}, it has ${order.len} type parameter(s)'@error, call.pos)
		return false
	}
	for j, ta in call.data.call.poly_args {
		if c.cat_tid_has_poly(ta) {
			// a call inside another template's body; its instance copies bake instead
			return false
		}
		// Bake polymorphic type argument instances (`mem.new.<Box.<int>>()`) first
		resolved := c.bake_type_instance(code_ast, ta, call.pos, scope_id) or {
			c.cat_error(code_ast, err.msg(), call.pos)
			return false
		}
		binds[order[j]] = c.bake_concrete(resolved, scope_id)
	}

	// Infer (remaining?) parameters from the call's argument types
	args := []ast.ExprId{cap: call.data.call.exprs.len + 1, @allocator: code_ast.allocator}
	if tmpl.is_method {
		callee := code_ast.expr(call.data.call.left)
		if callee.kind == .member && !call.data.call.is_receiver_injected {
			args << callee.data.ident.left
		}
	}
	for _, a in call.data.call.exprs {
		args << a
	}
	param_order := []int{cap: tmpl.src.fn_data(fe).params.len, @allocator: c.allocator}
	literal_order := []int{@allocator: c.allocator}
	defer {
		args.free()
		param_order.free()
		literal_order.free()
	}
	for pi, prm in tmpl.src.fn_data(fe).params {
		if pi >= args.len {
			break
		}
		if c.types_reg.get(prm.tid).kind == .poly_param && c.bake_is_literal_arg(code_ast, scope_id, args[pi]) {
			literal_order << pi
			continue
		}
		param_order << pi
	}
	for _, li in literal_order {
		param_order << li
	}
	for _, pi in param_order {
		prm := tmpl.src.fn_data(fe).params[pi]
		if !c.cat_tid_has_poly(prm.tid) {
			continue
		}
		prec := c.types_reg.get(prm.tid)
		if pi in literal_order && prec.kind == .poly_param && prec.data.named.ident in binds {
			if code_ast.expr(args[pi]).kind == .enum_value || c.bake_is_number_tid(binds[prec.data.named.ident]) {
				continue
			}
		}
		at := c.infer.infer_type_from_expr(code_ast, scope_id, args[pi]) or {
			c.bake_defer(call.pos, 'cannot infer type of argument ${pi + 1} in call to polymorphic function "${tmpl.ident}": ${err.msg()}'@temp)
			return false
		}
		if c.cat_tid_has_poly(at) {
			// a call inside another template's body; its instance copies bake instead
			return false
		}
		resolved := c.facts.resolve_type(at, scope_id, ptr: false)
		concrete := c.bake_type_instance(code_ast, resolved, call.pos, scope_id) or {
			c.cat_error(code_ast, err.msg(), call.pos)
			return false
		}
		crec := c.types_reg.get(c.types_reg.with_refs(concrete, 0))
		if crec.kind == .deferred || crec.kind == .tref {
			c.bake_defer(call.pos, 'cannot infer type of argument ${pi + 1} in call to polymorphic function "${tmpl.ident}": `${c.types_reg.ident(concrete)}` does not resolve to a type'@temp)
			return false
		}
		// default untyped literals (`untyped_int`->`int`, `untyped_float`->`f64`) so a `$T`
		// bound from a bare literal is a concrete type, container elements included
		concrete = c.bake_default_deep(concrete)
		if !c.bake_unify(prm.tid, concrete, scope_id, binds) {
			if prec.kind == .poly_param && prec.data.named.ident in binds {
				bound := binds[prec.data.named.ident]
				if c.bake_is_number_tid(bound) && c.bake_is_number_tid(concrete) && c.types_reg.refs(concrete) == 0 {
					continue
				}
				arg_ident := c.types_reg.fqi(concrete) or { c.types_reg.ident(concrete) }
				bound_ident := c.types_reg.fqi(bound) or { c.types_reg.ident(bound) }
				c.cat_error(code_ast, 'cannot bind type parameter `\$${prec.data.named.ident}` of "${tmpl.ident}": argument ${pi + 1} is `${arg_ident}` but another argument is already using `\$${prec.data.named.ident}` as `${bound_ident}`'@error, call.pos)
				return false
			}
			c.cat_error(code_ast, 'cannot bind type parameter of "${tmpl.ident}": argument ${pi + 1} type `${c.types_reg.ident(concrete)}` does not match parameter type `${c.types_reg.ident(prm.tid)}`'@error, call.pos)
			return false
		}
	}
	for _, name in order {
		if name !in binds {
			c.cat_error(code_ast, 'type parameter `\$${name}` of polymorphic function "${tmpl.ident}" could not be inferred, pass it explicitly via `${tmpl.ident}.<...>(...)`'@error, call.pos)
			return false
		}
	}

	// NOTE: `$modify` may statically reassign type parameters before the body is baked
	error_msg := ''
	if tmpl.src.fn_data(fe).modify_body != ast.c_nothing {
		c.bake_apply_modify_reassignments(tmpl.src, tmpl.src.fn_data(fe).modify_body, binds, scope_id)
	}

	if tmpl.is_method {
		recv_subst := c.subst_poly_tid(code_ast, tmpl.src.fn_data(fe).params[0].tid, binds)
		// a `Thread.<$T>` receiver substitutes to `Thread.<int>`: bake its instance first
		recv_bound := c.bake_type_instance(code_ast, recv_subst, call.pos, tmpl.scope_id) or {
			c.cat_error(code_ast, err.msg(), call.pos)
			return false
		}
		resolved_recv := c.facts.resolve_type(c.types_reg.with_refs(recv_bound, 0), tmpl.scope_id, ptr: false, alias: true)

		// Array receiver (`fn (xs []Box.<$T>) f()`) is a method on the *element* type
		rrec := c.types_reg.get(resolved_recv)
		element_recv := if rrec.kind == .array {
			rrec.data.wrap.value_type
		} else if rrec.kind == .fixed_array {
			rrec.data.fa.value_type
		} else {
			resolved_recv
		}
		base := c.facts.resolve_type(c.types_reg.with_refs(element_recv, 0), tmpl.scope_id, ptr: false, alias: true)
		bkind := c.types_reg.kind_of(base)
		if bkind != .struct_type && bkind != .union_type
			&& !(bkind == .deferred && c.types_reg.get(base).data.named.poly_args.len > 0) {
			c.cat_error(code_ast, 'cannot bake method "${tmpl.ident}" on receiver type `${c.types_reg.ident(recv_bound)}`: methods require a struct or union receiver'@error, call.pos)
			return false
		}
	}

	key_parts := []string{cap: order.len, @allocator: c.allocator}
	for _, name in order {
		key_parts << c.bake_type_key(binds[name])
	}
	joined := key_parts.join('|', c.allocator)
	bind_key := c.facts.intern('|${joined}'@(c.allocator))
	c.allocator.free(joined.str)
	defer {
		key_parts.free()
	}

	mangled := tmpl.baked[bind_key] or { '' }
	if mangled == '' {
		if tmpl.baked.len >= c_max_bake_instances {
			c.cat_error(code_ast, 'polymorphic function "${fqi}" exceeded ${c_max_bake_instances} instantiations, it is likely instantiating itself. For example via `fn x(a \$T) { x([a]) }`'@error, call.pos)
			return false
		}
		mangled = c.bake_mangle(tmpl.ident, order, binds, []string{})
		for _, taken in tmpl.baked {
			if taken == mangled {
				// a type with the same name from another module is not the same type
				c.allocator.free(mangled.str)
				mangled = c.bake_mangle(tmpl.ident, order, binds, key_parts)
				break
			}
		}
		mangled = c.facts.intern(mangled)
		if tmpl.origin_id != code_ast.scope_id && c.comptime_stack.len > 0 {
			// TODO: module finalize runs on the module's *private* facts.
			// instances baked into another module's AST here is lost on merge.
			c.bake_module_pending = true
			return false
		}
		tmpl.baked[bind_key] = mangled
		if tmpl.origin_id != code_ast.scope_id {
			c.bake_register_binding_types(binds, scope_id, tmpl.scope_id)
		}
		// the `TInfo` of every bound type answers the body's `$typeof`/`$sizeof`/`$for`
		tinfos := []BakeTInfo{cap: order.len, @allocator: c.allocator}
		for _, name in order {
			resolved := c.facts.resolve_type(binds[name], scope_id, ptr: false, alias: true, nested: true)
			bti := c.typeinfo_from_type(code_ast, resolved, c.no_visited(), true) or { continue }
			tinfos << BakeTInfo{
				ident: name
				ti:    bti
			}
		}
		inst := c.bake_instantiate(code_ast, tmpl, mangled, binds, tinfos, call.pos)
		if code_ast.has_errors() {
			c.free_bake_tinfos(tinfos)
			return false
		}
		modify_id := inst.modify_id
		tmk := c.facts.module_alias_for(tmpl.origin_id) or { '' }
		ast_alias := ''
		if modify_id != ast.c_nothing && tmk != '' && c.module_ast(tmk) != code_ast && c.baking_ast != nil {
			// NOTE: `code_ast` is a module, `bake_poly_calls` moves the `$modify` to the finalized AST
			saved_mod_stats := c.module_stats_push(tmk)
			c.bake_resolve_comptime_stmt(c.module_ast(tmk), modify_id, tinfos)
			c.module_stats_pop(tmk, saved_mod_stats)
			ast_alias = tmk
		} else if modify_id != ast.c_nothing && tmk != '' && c.module_ast(tmk) != code_ast {
			// NOTE: Evaluate `$modify` on the *finalized* AST, not inside the module
			mod_ast := c.module_ast(tmk)
			prog_modify := code_ast.copy_stmt_from(mod_ast, modify_id)
			c.facts.stats.add(stats_stmt(code_ast, code_ast.stmt(prog_modify)))
			c.bake_resolve_comptime_stmt(code_ast, prog_modify, tinfos)
			saved_mod_stats := c.module_stats_push(tmk)
			c.comptime_delete_stmt(mod_ast, modify_id)
			c.module_stats_pop(tmk, saved_mod_stats)
			modify_id = prog_modify
		}
		c.free_bake_tinfos(tinfos)
		if code_ast.has_errors() {
			return false
		}
		if modify_id != ast.c_nothing {
			if ast_alias == '' && c.baking_ast != nil {
				ast_alias = c.facts.module_alias_for(code_ast.scope_id) or {
					c.cat_error(code_ast, 'cannot find the module AST of the call to polymorphic function "${fqi}"'@error, call.pos)
					return false
				}
			}
			pending << PendingModify{
				ast_alias:   ast_alias
				modify_body: modify_id
				error_msg:   error_msg
				err:         inst.body_error
			}
		}
	}

	// rewrite the call's callee to the concrete instance
	new_call := code_ast.expr(call_id)
	if new_call.data.call.poly_args.len > 0 {
		new_call.data.call.poly_args = []types.TypeId{@allocator: c.allocator}
		code_ast.set_expr(call_id, new_call)
	}
	callee := code_ast.expr(new_call.data.call.left)
	callee.data.ident.value = mangled
	code_ast.set_expr(new_call.data.call.left, callee)
	return true
}

// bake_mangle ensures a C identifier safe instance name, e.g. `max_int`, `new_ref_Point`.
fn (c &Cat) bake_mangle(ident string, order []string, binds #[string]types.TypeId, scoped []string) string {
	out := ident.clone(c.allocator)
	for i, name in order {
		type_ident := if i < scoped.len {
			scoped[i]
		} else {
			c.types_reg.ident(binds[name])
		}
		sane := c.bake_sanitize_type_ident(type_ident)
		grown := '${out}_${sane}'@(c.allocator)
		c.allocator.free(out.str)
		c.allocator.free(sane.str)
		out = grown
	}
	return out
}

fn (c &Cat) bake_sanitize_type_ident(ident string) string {
	a := ident.replace('&', 'ref_', c.allocator)
	b := a.replace('[]', 'arr_', c.allocator)
	c.allocator.free(a.str)
	d := b.replace('#[', 'map_', c.allocator)
	c.allocator.free(b.str)
	out := []u8{cap: int(d.len) + 1, @allocator: c.allocator}
	for i := 0; i < int(d.len); i++ {
		ch := d.str[i]
		ok := (ch >= `a` && ch <= `z`) || (ch >= `A` && ch <= `Z`) || (ch >= `0` && ch <= `9`) || ch == `_`
		if ch == `$` {
			continue
		}
		out << if ok { ch } else { u8(`_`) }
	}
	c.allocator.free(d.str)
	out << u8(0) // the string below views the bytes, C interop needs the NUL
	return string{
		str: &u8(out.data)
		len: u32(out.len - 1)
	}
}

// bake_type_key returns the instance key part for `tid`, the fqi of the declared type when
// known (`&T` differs from `T`; a composite composes the key of what it holds, so
// `#[string]Pt` of one module is not the `#[string]Pt` of another).
fn (c &Cat) bake_type_key(tid types.TypeId) string {
	rec := c.types_reg.get(tid)
	if rec.refs > 0 {
		return c.facts.intern('&${c.bake_type_key(c.types_reg.with_refs(tid, rec.refs - 1))}'@(c.allocator))
	}
	if rec.kind == .struct_type || rec.kind == .union_type {
		if rec.data.st.scope_id != '' {
			return c.facts.intern('${rec.data.st.scope_id}.${rec.data.st.ident}'@(c.allocator))
		}
	}
	if rec.kind == .enum_type {
		if rec.data.en.scope_id != '' {
			return c.facts.intern('${rec.data.en.scope_id}.${rec.data.en.ident}'@(c.allocator))
		}
	}
	if rec.kind == .tref || rec.kind == .deferred {
		lookup := if rec.data.named.scope_id != '' {
			rec.data.named.scope_id
		} else {
			w.c_global_ident
		}
		resolved := c.facts.resolve_type(tid, lookup, ptr: false, alias: true)
		if resolved != tid {
			rrec := c.types_reg.get(resolved)
			if rrec.kind != .tref && rrec.kind != .deferred {
				return c.bake_type_key(resolved)
			}
		}
		if rec.data.named.scope_id != '' {
			return c.facts.intern('${rec.data.named.scope_id}.${rec.data.named.ident}'@(c.allocator))
		}
	}
	if rec.kind == .array {
		return c.facts.intern('[]${c.bake_type_key(rec.data.wrap.value_type)}'@(c.allocator))
	}
	if rec.kind == .fixed_array {
		return c.facts.intern('[${rec.data.fa.len}]${c.bake_type_key(rec.data.fa.value_type)}'@(c.allocator))
	}
	if rec.kind == .map_type {
		return c.facts.intern('#[${c.bake_type_key(rec.data.mp.key_type)}]${c.bake_type_key(rec.data.mp.value_type)}'@(c.allocator))
	}
	return c.types_reg.ident(tid)
}

// bake_body_segment returns the scope segment the parser entered for `fe`'s body
// (`<ident>`, methods `<Receiver>.<ident>` - see `parser/expr.w`).
fn (c &Cat) bake_body_segment(fd &ast.FnExprData, ident string) string {
	if !fd.is_method || fd.params.len == 0 {
		return ident
	}
	receiver_type := fd.params[0].tid
	rrec := c.types_reg.get(receiver_type)
	recv_ident := if rrec.refs > 0 && (rrec.kind == .primitive || rrec.kind == .void_type || rrec.kind == .nil_type) {
		c.types_reg.ident(receiver_type)
	} else {
		c.types_reg.bare_ident(c.types_reg.with_refs(receiver_type, 0))
	}
	return c.facts.intern('${recv_ident}.${ident}'@(c.allocator))
}

// NOTE: port: W has no tuples
fn (c &Cat) bake_instantiate(code_ast &ast.Ast, tmpl &PolyTemplate, mangled string, binds #[string]types.TypeId, tinfos []BakeTInfo, pos w.Pos) BakeInstantiateRetRes {
	// NOTE: port: the template's module tree is picked here, the host's caller passes it
	mk := c.facts.module_alias_for(tmpl.origin_id) or { '' }
	if mk == '' || c.module_ast(mk) == code_ast {
		return c.bake_instantiate_in(code_ast, tmpl, mangled, binds, tinfos, pos)
	}
	saved_stats := c.module_stats_push(mk)
	mod_ast := c.module_ast(mk)
	res := c.bake_instantiate_in(mod_ast, tmpl, mangled, binds, tinfos, pos)
	c.move_module_errors(mod_ast, code_ast)
	c.module_stats_pop(mk, saved_stats)
	return res
}

// bake_instantiate_in is `bake_instantiate` in the tree owning the template.
// NOTE: port: W has no tuples
fn (c &Cat) bake_instantiate_in(code_ast &ast.Ast, tmpl &PolyTemplate, mangled string, binds #[string]types.TypeId, tinfos []BakeTInfo, pos w.Pos) BakeInstantiateRetRes {
	first_expr := code_ast.exprs.len
	new_id := code_ast.copy_stmt_from(tmpl.src, tmpl.decl_id)
	// Account for the sugar/comptime nodes the copy brought along
	inst_stats := stats_stmt(code_ast, code_ast.stmt(new_id))
	c.facts.stats.add(inst_stats)
	c.comptime_const_expr_range(code_ast, first_expr)
	if inst_stats.desugar.heap_init_expr > u16(0) {
		// `&T{...}` in the instance desugars to `__heap_alloc` which needs `context.@allocator`...
		c.facts.code.has_context = true
	}
	decl := code_ast.stmt(new_id)
	fe_id := decl.data.decl.value
	fe := code_ast.expr(fe_id)
	parent := code_ast.fn_data(fe).scope_id
	old_segment := c.bake_body_segment(code_ast.fn_data(fe), tmpl.ident)

	modify_id := code_ast.fn_data(fe).modify_body
	code_ast.fn_data(fe).modify_body = ast.c_nothing
	code_ast.fn_data(fe).value = mangled
	code_ast.set_expr(fe_id, fe)
	decl.data.decl.ident = mangled
	code_ast.set_stmt(new_id, decl)

	// Resolve `$sizeof`/`$typeof` over the used types, unroll `$for` and fold `$if`
	// *before* the substitution renames `T` (the host's `bake_resolve_comptime_stmt`)
	// NOTE: the `$modify` block must resolve *before* the substitution renames `T` - the rename
	// drops the `&` of a reference binding, so a later resolve would report the pointee type.
	if modify_id != ast.c_nothing {
		c.bake_resolve_comptime_stmt(code_ast, modify_id, tinfos)
		if code_ast.has_errors() {
			return BakeInstantiateRetRes{}
		}
	}
	body_error := BakeError{
		fqi:     c.facts.intern('${tmpl.scope_id}.${tmpl.ident}'@(c.allocator))
		mangled: mangled
		pos:     pos
	}
	errors_before := code_ast.errors.len
	c.bake_resolve_comptime_stmt(code_ast, code_ast.fn_data(fe).body, tinfos)
	if code_ast.errors.len > errors_before {
		if modify_id == ast.c_nothing {
			return BakeInstantiateRetRes{}
		}
		// prioritize `$modify` errors over AST errors (e.g. `$for` over a non-struct).
		body_error = BakeError{
			kind:    .body
			fqi:     body_error.fqi
			mangled: mangled
			msg:     code_ast.errors[errors_before].text
			pos:     pos
		}
		for code_ast.errors.len > errors_before {
			code_ast.errors.delete(code_ast.errors.len - 1)
		}
	}

	// substitute `$T` tids and bare `T` references, then instantiate any substituted
	// `.<...>` type references in the signature (the host's `bake_type_instance`)
	c.subst_poly_in_expr(code_ast, fe_id, binds)
	fe = code_ast.expr(fe_id)
	new_params := []ast.FnParam{cap: code_ast.fn_data(fe).params.len, @allocator: code_ast.allocator}
	for _, prm in code_ast.fn_data(fe).params {
		ptid := c.bake_type_instance(code_ast, prm.tid, pos, tmpl.scope_id) or {
			c.cat_error(code_ast, err.msg(), pos)
			prm.tid
		}
		new_params << ast.FnParam{
			pos:         prm.pos
			ident:       prm.ident
			tid:         ptid
			is_variadic: prm.is_variadic
		}
	}
	code_ast.fn_data(fe).params = new_params

	code_ast.fn_data(fe).poly_params = []ast.PolyParamDecl{@allocator: code_ast.allocator}
	code_ast.fn_data(fe).return_tid = c.bake_type_instance(code_ast, code_ast.fn_data(fe).return_tid, pos, tmpl.scope_id) or {
		c.cat_error(code_ast, err.msg(), pos)
		code_ast.fn_data(fe).return_tid
	}
	code_ast.set_expr(fe_id, fe)

	new_segment := c.bake_body_segment(code_ast.fn_data(fe), mangled)
	op := c.facts.intern('${parent}.${old_segment}'@(c.allocator))
	np := c.facts.intern('${parent}.${new_segment}'@(c.allocator))
	c.bake_copy_scopes(code_ast, op, np, binds)
	if modify_id != ast.c_nothing {
		c.subst_poly_in_stmt(code_ast, modify_id, binds)
		c.bake_remap_scope_in_stmt(code_ast, modify_id, op, np)
	}
	if body_error.kind != .none {
		return BakeInstantiateRetRes{
			modify_id:  modify_id
			body_error: body_error
		}
	}
	c.bake_remap_scope_in_expr(code_ast, fe_id, op, np)

	// Insert the instance where the template was declared
	c.bake_insert_decl(code_ast, new_id, tmpl.origin_id, tmpl.body_index)
	if tmpl.is_pub {
		c.mi_set_pub_decl(c.facts.intern('${tmpl.scope_id}.${mangled}'@(c.allocator)), true)
	}

	single := []ast.StmtId{cap: 1, @allocator: code_ast.allocator}
	single << new_id
	c.resolve_types_in(code_ast, single, tmpl.scope_id)
	c.inject_method_receivers(code_ast, single)
	single.free()

	if c.cmp_rewrite_allowed(code_ast) {
		inst_fn := code_ast.expr(fe_id)
		c.rewrite_cmp_fn(code_ast, inst_fn)
		if c.rewrite_state.cmp_rewritten && !c.is_merged(w.c_cmp_module) {
			c.inject_import(code_ast, w.c_cmp_module)
		}
	} else if !c.rewrite_state.is_comptime_compile {
		inst_fn := code_ast.expr(fe_id)
		c.rewrite_state.cmp_user_ops_only = true
		c.rewrite_cmp_fn(code_ast, inst_fn)
		c.rewrite_state.cmp_user_ops_only = false
	}
	return BakeInstantiateRetRes{
		modify_id:  modify_id
		body_error: body_error
	}
}

// bake_insert_decl inserts instance decl `new_id` where the template was declared.
fn (c &Cat) bake_insert_decl(code_ast &ast.Ast, new_id ast.StmtId, origin_id string, body_index int) {
	insert_at := if origin_id == code_ast.scope_id && body_index < code_ast.body.len {
		body_index
	} else {
		0
	}
	code_ast.body.insert(insert_at, new_id)
}

// bake_copy_scopes duplicates the template's scope subtree (`op` and children) under `np`,
// substituting every object's `$T` tid, so the instance's locals/params resolve like the
// parser registered them.
fn (c &Cat) bake_copy_scopes(code_ast &ast.Ast, op string, np string, binds #[string]types.TypeId) {
	n := c.facts.scopes.len
	for i := 0; i < n; i++ {
		name := c.facts.scopes[i].name
		remapped := c.remap_sid(name, op, np)
		if remapped == name {
			continue
		}
		num := c.facts.scopes[i].objects.len
		for j := 0; j < num; j++ {
			obj := c.facts.scopes[i].objects[j]
			c.facts.insert(remapped, facts.ObjectRec{
				kind:    obj.kind
				ident:   obj.ident
				tid:     c.subst_poly_tid(code_ast, obj.tid, binds)
				hints:   obj.hints
				foreign: obj.foreign
			})
		}
	}
}

// subst_poly_tid returns `tid` with its `$T`/`$N` parameters replaced per `binds`.
// A named type whose ident is a bound parameter substitutes too (a template point at type both `$T` and `T`, like `fn give(v $T) !T`).
fn (c &Cat) subst_poly_tid(code_ast &ast.Ast, tid types.TypeId, binds #[string]types.TypeId) types.TypeId {
	if tid <= 0 || binds.len == 0 {
		return tid
	}
	rec := c.types_reg.get(tid)
	named := rec.kind == .tref || rec.kind == .deferred
	if rec.kind == .poly_param || (named && rec.data.named.poly_args.len == 0) {
		bound := binds[rec.data.named.ident] or { return tid }
		if rec.refs == 0 {
			return bound
		}
		return c.types_reg.with_refs(bound, c.types_reg.refs(bound) + rec.refs)
	}
	if rec.kind == .option || rec.kind == .result || rec.kind == .array {
		inner := c.subst_poly_tid(code_ast, rec.data.wrap.value_type, binds)
		if inner == rec.data.wrap.value_type {
			return tid
		}
		if rec.kind == .array {
			return c.types_reg.with_refs(c.types_reg.add_array(inner), rec.refs)
		}
		return c.types_reg.add(types.TypeRec{
			kind: rec.kind
			refs: rec.refs
			data: types.TypeData{
				wrap: types.WrapData{
					value_type: inner
				}
			}
		})
	}
	if rec.kind == .fixed_array {
		inner := c.subst_poly_tid(code_ast, rec.data.fa.value_type, binds)
		flen := rec.data.fa.len
		if flen < 0 && rec.data.fa.len_expr > 0 {
			// `[N]T` of a `.<$N int, $T>` declaration takes its length from the bound value
			le := code_ast.expr(rec.data.fa.len_expr)
			if le.kind == .ident {
				if lb := binds[le.data.ident.value] {
					if c.types_reg.kind_of(lb) == .poly_value {
						flen = c.types_reg.get(lb).data.poly.value
					}
				}
			}
		}
		if inner == rec.data.fa.value_type && flen == rec.data.fa.len {
			return tid
		}
		len_expr := if flen >= 0 { u32(0) } else { rec.data.fa.len_expr }
		out := c.types_reg.add_fixed_array(inner, flen, len_expr)
		return c.types_reg.with_refs(out, rec.refs)
	}
	if rec.kind == .map_type {
		k := c.subst_poly_tid(code_ast, rec.data.mp.key_type, binds)
		v := c.subst_poly_tid(code_ast, rec.data.mp.value_type, binds)
		if k == rec.data.mp.key_type && v == rec.data.mp.value_type {
			return tid
		}
		return c.types_reg.with_refs(c.types_reg.add_map(k, v), rec.refs)
	}
	if rec.kind == .fn_type {
		params := []types.ParamRec{cap: rec.data.fnt.params.len, @allocator: c.types_reg.allocator}
		changed := false
		for _, p in rec.data.fnt.params {
			sp := c.subst_poly_tid(code_ast, p.tid, binds)
			if sp != p.tid {
				changed = true
			}
			params << types.ParamRec{ident: p.ident, tid: sp, is_variadic: p.is_variadic}
		}
		srt := c.subst_poly_tid(code_ast, rec.data.fnt.return_type, binds)
		if !changed && srt == rec.data.fnt.return_type {
			params.free()
			return tid
		}
		return c.types_reg.with_refs(c.types_reg.add_fn_like(tid, params, srt, 0), rec.refs)
	}
	if rec.kind != .tref && rec.kind != .deferred {
		return tid
	}
	if rec.data.named.poly_args.len == 0 {
		return tid
	}
	args := []types.TypeId{cap: rec.data.named.poly_args.len, @allocator: c.types_reg.allocator}
	changed := false
	for _, pa in rec.data.named.poly_args {
		sa := c.subst_poly_tid(code_ast, pa, binds)
		if sa != pa {
			changed = true
		}
		args << sa
	}
	if !changed {
		args.free()
		return tid
	}
	return c.types_reg.add(types.TypeRec{
		kind: rec.kind
		refs: rec.refs
		data: types.TypeData{
			named: types.NamedData{
				scope_id:  rec.data.named.scope_id
				ident:     rec.data.named.ident
				poly_args: args
			}
		}
	})
}

// bake_unify binds all `$T` parameters in `param` to the concrete `arg` type.
fn (c &Cat) bake_unify(param types.TypeId, arg types.TypeId, scope_id string, binds #[string]types.TypeId) bool {
	if !c.cat_tid_has_poly(param) {
		return true
	}
	if arg <= 0 {
		return false
	}
	p := c.types_reg.get(param)
	if p.kind == .poly_param {
		arefs := c.types_reg.refs(arg)
		if arefs < p.refs {
			return false
		}
		bound := c.types_reg.default_type(c.types_reg.with_refs(arg, arefs - p.refs))
		if p.data.named.ident in binds {
			existing := binds[p.data.named.ident]
			if c.types_reg.ident(existing) != c.types_reg.ident(bound) {
				return false
			}
			// a type with the same name from another module is not the same type
			if e_id := c.types_reg.fqi(c.facts.resolve_type(existing, scope_id, ptr: false, alias: true)) {
				if b_id := c.types_reg.fqi(c.facts.resolve_type(bound, scope_id, ptr: false, alias: true)) {
					return e_id == b_id
				}
			}
			if e_sig := type_field_signature(c.types_reg, existing) {
				b_sig := type_field_signature(c.types_reg, bound) or { '' }
				same := b_sig == '' || e_sig == b_sig
				context.@allocator.free(e_sig.str)
				if b_sig != '' {
					context.@allocator.free(b_sig.str)
				}
				return same
			}
			return true
		}
		binds[p.data.named.ident] = bound
		return true
	}
	a := c.types_reg.get(arg)
	if (p.kind == .tref || p.kind == .deferred) && p.data.named.poly_args.len > 0 {
		base := c.types_reg.get(c.types_reg.with_refs(arg, 0))
		arg_ident := if base.kind == .struct_type || base.kind == .union_type {
			base.data.st.ident
		} else if base.kind == .tref || base.kind == .deferred {
			base.data.named.ident
		} else {
			''
		}
		inst := c.decls.poly_instances[arg_ident] or { return false }
		if inst.template_ident != p.data.named.ident {
			return false
		}
		if inst.args.len != p.data.named.poly_args.len {
			return false
		}
		for j, pa in p.data.named.poly_args {
			if !c.bake_unify(pa, inst.args[j], scope_id, binds) {
				return false
			}
		}
		return true
	}
	if p.kind == .array && a.kind == .array {
		return c.bake_unify(p.data.wrap.value_type, a.data.wrap.value_type, scope_id, binds)
	}
	if p.kind == .fixed_array && a.kind == .fixed_array {
		return c.bake_unify(p.data.fa.value_type, a.data.fa.value_type, scope_id, binds)
	}
	if p.kind == .map_type && a.kind == .map_type {
		return c.bake_unify(p.data.mp.key_type, a.data.mp.key_type, scope_id, binds) && c.bake_unify(p.data.mp.value_type, a.data.mp.value_type, scope_id, binds)
	}
	if (p.kind == .option && a.kind == .option) || (p.kind == .result && a.kind == .result) {
		return c.bake_unify(p.data.wrap.value_type, a.data.wrap.value_type, scope_id, binds)
	}
	if p.kind == .fn_type && a.kind == .fn_type {
		if p.data.fnt.params.len != a.data.fnt.params.len {
			return false
		}
		for i, pp in p.data.fnt.params {
			if !c.bake_unify(pp.tid, a.data.fnt.params[i].tid, scope_id, binds) {
				return false
			}
		}
		if p.data.fnt.return_type != types.c_tid_nothing {
			if a.data.fnt.return_type != types.c_tid_nothing {
				return c.bake_unify(p.data.fnt.return_type, a.data.fnt.return_type, scope_id, binds)
			}
			return false
		}
		return true
	}
	return false
}

// subst_poly_arr returns `ids` with each tid substituted per `binds` (a fresh array if any
// changed, else the same one).
fn (c &Cat) subst_poly_arr(code_ast &ast.Ast, ids []types.TypeId, binds #[string]types.TypeId) []types.TypeId {
	changed := false
	out := []types.TypeId{cap: ids.len, @allocator: code_ast.allocator}
	for _, t in ids {
		s := c.subst_poly_tid(code_ast, t, binds)
		if s != t {
			changed = true
		}
		out << s
	}
	if !changed {
		out.free()
		return ids
	}
	return out
}

// subst_poly_in_expr rewrites every `$T` tid (and bare `T` type reference) inside expr
// `id`'s subtree to its concrete binding. The subtree must be a fresh copy (see
// `ast.copy_expr`); template nodes are never mutated.
fn (c &Cat) subst_poly_in_expr(code_ast &ast.Ast, id ast.ExprId, binds #[string]types.TypeId) {
	if id == ast.c_nothing {
		return
	}
	e := code_ast.expr(id)
	match e.kind {
		.fn_expr {
			code_ast.fn_data(e).return_tid = c.subst_poly_tid(code_ast, code_ast.fn_data(e).return_tid, binds)
			new_params := []ast.FnParam{cap: code_ast.fn_data(e).params.len, @allocator: code_ast.allocator}
			for _, prm in code_ast.fn_data(e).params {
				new_params << ast.FnParam{
					pos:         prm.pos
					ident:       prm.ident
					tid:         c.subst_poly_tid(code_ast, prm.tid, binds)
					is_variadic: prm.is_variadic
				}
			}
			code_ast.fn_data(e).params = new_params
			code_ast.set_expr(id, e)
			c.subst_poly_in_stmt(code_ast, code_ast.fn_data(e).body, binds)
		}
		.group, .cast_expr {
			e.data.group.tid = c.subst_poly_tid(code_ast, e.data.group.tid, binds)
			code_ast.set_expr(id, e)
			c.subst_poly_in_expr(code_ast, e.data.group.left, binds)
		}
		.array_init {
			e.data.array_ini.tid = c.subst_poly_tid(code_ast, e.data.array_ini.tid, binds)
			code_ast.set_expr(id, e)
			c.subst_poly_in_expr(code_ast, e.data.array_ini.init_id, binds)
			c.subst_poly_in_expr(code_ast, e.data.array_ini.cap_id, binds)
			c.subst_poly_in_expr(code_ast, e.data.array_ini.len_id, binds)
			c.subst_poly_in_expr(code_ast, e.data.array_ini.alloc_id, binds)
			for _, x in e.data.array_ini.exprs {
				c.subst_poly_in_expr(code_ast, x, binds)
			}
		}
		.map_init {
			e.data.map_ini.key_tid = c.subst_poly_tid(code_ast, e.data.map_ini.key_tid, binds)
			e.data.map_ini.value_tid = c.subst_poly_tid(code_ast, e.data.map_ini.value_tid, binds)
			code_ast.set_expr(id, e)
			c.subst_poly_in_expr(code_ast, e.data.map_ini.alloc_id, binds)
			for _, kv in e.data.map_ini.kvs {
				c.subst_poly_in_expr(code_ast, kv.key, binds)
				c.subst_poly_in_expr(code_ast, kv.value, binds)
			}
		}
		.struct_init {
			e.data.struct_ini.poly_args = c.subst_poly_arr(code_ast, e.data.struct_ini.poly_args, binds)
			has_bind := e.data.struct_ini.value in binds
			if has_bind && c.types_reg.refs(binds[e.data.struct_ini.value]) > 0 && e.data.struct_ini.kvs.len == 0 {
				nil_id := code_ast.make_expr(ast.Expr{
					kind: .nil_lit
					pos:  e.pos
				})
				code_ast.set_expr(id, ast.Expr{
					kind: .cast_expr
					pos:  e.pos
					data: ast.ExprData{
						group: ast.GroupData{
							left:         nil_id
							tid:          binds[e.data.struct_ini.value]
							is_generated: true
						}
					}
				})
				return
			}
			if has_bind {
				// bare `T{...}` init of the bound type
				bound := c.types_reg.with_refs(binds[e.data.struct_ini.value], 0)
				e.data.struct_ini.value = c.types_reg.bare_ident(bound)
				brec := c.types_reg.get(bound)
				if brec.kind == .tref || brec.kind == .deferred {
					// The bound type may not be visible from the template's own scope??
					e.data.struct_ini.origin_scope_id = brec.data.named.scope_id
				} else if brec.kind == .struct_type || brec.kind == .union_type {
					e.data.struct_ini.origin_scope_id = brec.data.st.scope_id
				} else if brec.kind == .enum_type {
					e.data.struct_ini.origin_scope_id = brec.data.en.scope_id
				}
			}
			code_ast.set_expr(id, e)
			for _, kv in e.data.struct_ini.kvs {
				c.subst_poly_in_expr(code_ast, kv.key, binds)
				c.subst_poly_in_expr(code_ast, kv.value, binds)
			}
		}
		.call {
			// `T(v)` cast to poly identifier `T` (not a call)
			callee := code_ast.expr(e.data.call.left)
			if callee.kind == .ident && e.data.call.exprs.len == 1 && e.data.call.poly_args.len == 0
				&& e.data.call.or_block == ast.c_nothing {
				if callee.data.ident.value in binds {
					arg := e.data.call.exprs[0]
					code_ast.set_expr(id, ast.Expr{
						kind: .cast_expr
						pos:  e.pos
						data: ast.ExprData{
							group: ast.GroupData{
								left: arg
								tid:  binds[callee.data.ident.value]
							}
						}
					})
					code_ast.set_expr(e.data.call.left, ast.Expr{
						kind: .mark
						pos:  e.pos
						data: ast.ExprData{
							mark: ast.MarkData{mark_kind: .deleted}
						}
					})
					c.subst_poly_in_expr(code_ast, arg, binds)
					return
				}
			}
			e.data.call.poly_args = c.subst_poly_arr(code_ast, e.data.call.poly_args, binds)
			e.data.call.thread_tid = c.subst_poly_tid(code_ast, e.data.call.thread_tid, binds)
			code_ast.set_expr(id, e)
			c.subst_poly_in_expr(code_ast, e.data.call.left, binds)
			c.subst_poly_in_stmt(code_ast, e.data.call.or_block, binds)
			for _, x in e.data.call.exprs {
				c.subst_poly_in_expr(code_ast, x, binds)
			}
		}
		.comptime_expr {
			e.data.ct.poly_args = c.subst_poly_arr(code_ast, e.data.ct.poly_args, binds)
			code_ast.set_expr(id, e)
			c.subst_poly_in_expr(code_ast, e.data.ct.left, binds)
		}
		.string_inter {
			c.subst_poly_in_expr(code_ast, code_ast.sinter_data(e).at_expr, binds)
			for _, x in code_ast.sinter_data(e).exprs {
				c.subst_poly_in_expr(code_ast, x, binds)
			}
		}
		.ident {
			if e.data.ident.value in binds {
				// bare `T` used as a type identifier (e.g. `$sizeof(T)`)
				e.data.ident.value = c.types_reg.bare_ident(c.types_reg.with_refs(binds[e.data.ident.value], 0))
				code_ast.set_expr(id, e)
			}
		}
		.member, .enum_value {
			c.subst_poly_in_expr(code_ast, e.data.ident.left, binds)
			c.subst_poly_in_expr(code_ast, e.data.ident.dyn_ident, binds)
		}
		.infix, .assign {
			c.subst_poly_in_expr(code_ast, e.data.infix.left, binds)
			c.subst_poly_in_expr(code_ast, e.data.infix.right, binds)
		}
		.prefix {
			c.subst_poly_in_expr(code_ast, e.data.prefix.right, binds)
		}
		.index {
			c.subst_poly_in_expr(code_ast, e.data.index.left, binds)
			c.subst_poly_in_expr(code_ast, e.data.index.right, binds)
			c.subst_poly_in_stmt(code_ast, e.data.index.or_block, binds)
		}
		.if_expr {
			c.subst_poly_in_expr(code_ast, e.data.if.match_expr, binds)
			c.subst_poly_in_expr(code_ast, e.data.if.cond, binds)
			c.subst_poly_in_stmt(code_ast, e.data.if.body, binds)
			c.subst_poly_in_stmt(code_ast, e.data.if.else_id, binds)
			for _, el in e.data.if.elseif {
				c.subst_poly_in_expr(code_ast, el.cond, binds)
				c.subst_poly_in_stmt(code_ast, el.body, binds)
				for _, sid in el.prelude {
					c.subst_poly_in_stmt(code_ast, sid, binds)
				}
			}
		}
		else {}
	}
}

// subst_poly_in_stmt rewrites every `$T` tid inside stmt `id`'s subtree to its concrete binding.
fn (c &Cat) subst_poly_in_stmt(code_ast &ast.Ast, id ast.StmtId, binds #[string]types.TypeId) {
	if id == ast.c_nothing {
		return
	}
	s := code_ast.stmt(id)
	match s.kind {
		.assert_stmt, .expr_stmt, .return_stmt {
			c.subst_poly_in_expr(code_ast, s.data.es.expr, binds)
			c.subst_poly_in_expr(code_ast, s.data.es.message, binds)
		}
		.print_stmt {
			c.subst_poly_in_expr(code_ast, s.data.print.expr, binds)
		}
		.block {
			for _, sid in s.data.block.body {
				c.subst_poly_in_stmt(code_ast, sid, binds)
			}
		}
		.decl {
			s.data.decl.type_hint_tid = c.subst_poly_tid(code_ast, s.data.decl.type_hint_tid, binds)
			code_ast.set_stmt(id, s)
			c.subst_poly_in_expr(code_ast, s.data.decl.value, binds)
		}
		.for_stmt {
			c.subst_poly_in_stmt(code_ast, s.data.for.init, binds)
			c.subst_poly_in_expr(code_ast, s.data.for.cond, binds)
			c.subst_poly_in_expr(code_ast, s.data.for.incr, binds)
			c.subst_poly_in_stmt(code_ast, s.data.for.stmt_body, binds)
			for _, sid in s.data.for.prelude {
				c.subst_poly_in_stmt(code_ast, sid, binds)
			}
		}
		.comptime_stmt {
			c.subst_poly_in_stmt(code_ast, s.data.ct.stmt_body, binds)
		}
		.context_push, .defer_stmt {
			c.subst_poly_in_stmt(code_ast, s.data.defer.stmt_body, binds)
		}
		else {}
	}
}

// remap_sid rewrites scope id `sid` from `old_prefix` to `new_prefix` (the host's
// `bake_subst_scope_id`), so a baked instance's locals do not collide with the template's.
fn (c &Cat) remap_sid(sid string, old_prefix string, new_prefix string) string {
	if sid == old_prefix {
		return new_prefix
	}
	ol := int(old_prefix.len)
	if int(sid.len) > ol && sid.starts_with(old_prefix) && sid.at(ol) == `.` {
		return c.facts.intern('${new_prefix}${w.str_view(sid, ol, int(sid.len))}'@(c.allocator))
	}
	return sid
}

// bake_remap_scope_in_expr rewrites every scope-id field in expr `id`'s subtree.
fn (c &Cat) bake_remap_scope_in_expr(code_ast &ast.Ast, id ast.ExprId, op string, np string) {
	if id == ast.c_nothing {
		return
	}
	e := code_ast.expr(id)
	match e.kind {
		.ident, .member, .enum_value {
			e.data.ident.scope_id = c.remap_sid(e.data.ident.scope_id, op, np)
			code_ast.set_expr(id, e)
			c.bake_remap_scope_in_expr(code_ast, e.data.ident.left, op, np)
			c.bake_remap_scope_in_expr(code_ast, e.data.ident.dyn_ident, op, np)
		}
		.fn_expr {
			code_ast.fn_data(e).scope_id = c.remap_sid(code_ast.fn_data(e).scope_id, op, np)
			code_ast.set_expr(id, e)
			c.bake_remap_scope_in_stmt(code_ast, code_ast.fn_data(e).body, op, np)
		}
		.call {
			e.data.call.scope_id = c.remap_sid(e.data.call.scope_id, op, np)
			code_ast.set_expr(id, e)
			c.bake_remap_scope_in_expr(code_ast, e.data.call.left, op, np)
			c.bake_remap_scope_in_stmt(code_ast, e.data.call.or_block, op, np)
			for _, x in e.data.call.exprs {
				c.bake_remap_scope_in_expr(code_ast, x, op, np)
			}
		}
		.string_inter {
			code_ast.sinter_data(e).scope_id = c.remap_sid(code_ast.sinter_data(e).scope_id, op, np)
			code_ast.set_expr(id, e)
			c.bake_remap_scope_in_expr(code_ast, code_ast.sinter_data(e).at_expr, op, np)
			for _, x in code_ast.sinter_data(e).exprs {
				c.bake_remap_scope_in_expr(code_ast, x, op, np)
			}
		}
		.struct_init {
			e.data.struct_ini.origin_scope_id = c.remap_sid(e.data.struct_ini.origin_scope_id, op, np)
			code_ast.set_expr(id, e)
			for _, kv in e.data.struct_ini.kvs {
				c.bake_remap_scope_in_expr(code_ast, kv.key, op, np)
				c.bake_remap_scope_in_expr(code_ast, kv.value, op, np)
			}
		}
		.array_init {
			c.bake_remap_scope_in_expr(code_ast, e.data.array_ini.init_id, op, np)
			c.bake_remap_scope_in_expr(code_ast, e.data.array_ini.cap_id, op, np)
			c.bake_remap_scope_in_expr(code_ast, e.data.array_ini.len_id, op, np)
			c.bake_remap_scope_in_expr(code_ast, e.data.array_ini.alloc_id, op, np)
			for _, x in e.data.array_ini.exprs {
				c.bake_remap_scope_in_expr(code_ast, x, op, np)
			}
		}
		.map_init {
			c.bake_remap_scope_in_expr(code_ast, e.data.map_ini.alloc_id, op, np)
			for _, kv in e.data.map_ini.kvs {
				c.bake_remap_scope_in_expr(code_ast, kv.key, op, np)
				c.bake_remap_scope_in_expr(code_ast, kv.value, op, np)
			}
		}
		.infix, .assign {
			c.bake_remap_scope_in_expr(code_ast, e.data.infix.left, op, np)
			c.bake_remap_scope_in_expr(code_ast, e.data.infix.right, op, np)
		}
		.prefix {
			c.bake_remap_scope_in_expr(code_ast, e.data.prefix.right, op, np)
		}
		.index {
			c.bake_remap_scope_in_expr(code_ast, e.data.index.left, op, np)
			c.bake_remap_scope_in_expr(code_ast, e.data.index.right, op, np)
			c.bake_remap_scope_in_stmt(code_ast, e.data.index.or_block, op, np)
		}
		.group, .cast_expr {
			c.bake_remap_scope_in_expr(code_ast, e.data.group.left, op, np)
		}
		.comptime_expr {
			c.bake_remap_scope_in_expr(code_ast, e.data.ct.left, op, np)
		}
		.if_expr {
			c.bake_remap_scope_in_expr(code_ast, e.data.if.match_expr, op, np)
			c.bake_remap_scope_in_expr(code_ast, e.data.if.cond, op, np)
			c.bake_remap_scope_in_stmt(code_ast, e.data.if.body, op, np)
			c.bake_remap_scope_in_stmt(code_ast, e.data.if.else_id, op, np)
			for _, el in e.data.if.elseif {
				c.bake_remap_scope_in_expr(code_ast, el.cond, op, np)
				c.bake_remap_scope_in_stmt(code_ast, el.body, op, np)
				for _, sid in el.prelude {
					c.bake_remap_scope_in_stmt(code_ast, sid, op, np)
				}
			}
		}
		else {}
	}
}

// bake_remap_scope_in_stmt rewrites every scope-id field in stmt `id`'s subtree.
fn (c &Cat) bake_remap_scope_in_stmt(code_ast &ast.Ast, id ast.StmtId, op string, np string) {
	if id == ast.c_nothing {
		return
	}
	s := code_ast.stmt(id)
	match s.kind {
		.assert_stmt, .expr_stmt, .return_stmt {
			if s.kind == .assert_stmt {
				s.data.es.scope_id = c.remap_sid(s.data.es.scope_id, op, np)
				code_ast.set_stmt(id, s)
			}
			c.bake_remap_scope_in_expr(code_ast, s.data.es.expr, op, np)
			c.bake_remap_scope_in_expr(code_ast, s.data.es.message, op, np)
		}
		.print_stmt {
			c.bake_remap_scope_in_expr(code_ast, s.data.print.expr, op, np)
		}
		.block {
			s.data.block.scope_id = c.remap_sid(s.data.block.scope_id, op, np)
			code_ast.set_stmt(id, s)
			for _, sid in s.data.block.body {
				c.bake_remap_scope_in_stmt(code_ast, sid, op, np)
			}
		}
		.decl {
			s.data.decl.scope_id = c.remap_sid(s.data.decl.scope_id, op, np)
			code_ast.set_stmt(id, s)
			c.bake_remap_scope_in_expr(code_ast, s.data.decl.value, op, np)
		}
		.for_stmt {
			c.bake_remap_scope_in_stmt(code_ast, s.data.for.init, op, np)
			c.bake_remap_scope_in_expr(code_ast, s.data.for.cond, op, np)
			c.bake_remap_scope_in_expr(code_ast, s.data.for.incr, op, np)
			c.bake_remap_scope_in_stmt(code_ast, s.data.for.stmt_body, op, np)
			for _, sid in s.data.for.prelude {
				c.bake_remap_scope_in_stmt(code_ast, sid, op, np)
			}
		}
		.break_stmt, .continue_stmt {
			s.data.scoperef.scope_id = c.remap_sid(s.data.scoperef.scope_id, op, np)
			code_ast.set_stmt(id, s)
		}
		.comptime_stmt {
			s.data.ct.scope_id = c.remap_sid(s.data.ct.scope_id, op, np)
			code_ast.set_stmt(id, s)
			c.bake_remap_scope_in_stmt(code_ast, s.data.ct.stmt_body, op, np)
		}
		.context_push, .defer_stmt {
			c.bake_remap_scope_in_stmt(code_ast, s.data.defer.stmt_body, op, np)
		}
		else {}
	}
}

// BakeTInfo binds a template parameter name (`T`) to the `TInfo` of its bound type.
pub struct BakeTInfo {
	ident string
	ti    TInfo
}

// free_bake_tinfos frees `tinfos` and the `TInfo` of every entry.
fn (c &Cat) free_bake_tinfos(tinfos []BakeTInfo) {
	for _, t in tinfos {
		c.free_tinfo(t.ti)
	}
	tinfos.free()
}

// find_bake_tinfo returns the index of `ident` in `tinfos`, or -1.
fn (c &Cat) find_bake_tinfo(ident string, tinfos []BakeTInfo) int {
	for i, t in tinfos {
		if t.ident == ident {
			return i
		}
	}
	return -1
}

// bake_comptime_operand_ident returns the type ident a `$typeof(<ident>)`/`$sizeof(<ident>)`
// names, or '' for the `.<...>` argument forms.
fn (c &Cat) bake_comptime_operand_ident(code_ast &ast.Ast, id ast.ExprId) string {
	if id == ast.c_nothing {
		// `$sizeof(&T)` / `$sizeof([N]T)`
		return ''
	}
	inner := code_ast.expr(id)
	if inner.kind == .group {
		g := code_ast.expr(inner.data.group.left)
		if g.kind == .ident {
			return g.data.ident.value
		}
	} else if inner.kind == .ident {
		return inner.data.ident.value
	}
	return ''
}

// bake_resolve_comptime_stmt resolves `$sizeof`/`$typeof` nodes in a baked subtree to literals.
fn (c &Cat) bake_resolve_comptime_stmt(code_ast &ast.Ast, id ast.StmtId, tinfos []BakeTInfo) {
	if id == ast.c_nothing {
		return
	}
	s := code_ast.stmt(id)
	match s.kind {
		.block {
			for _, sid in s.data.block.body {
				c.bake_resolve_comptime_stmt(code_ast, sid, tinfos)
			}
		}
		.decl {
			c.bake_resolve_comptime_expr(code_ast, s.data.decl.value, tinfos)
		}
		.assert_stmt, .expr_stmt, .return_stmt {
			c.bake_resolve_comptime_expr(code_ast, s.data.es.expr, tinfos)
			c.bake_resolve_comptime_expr(code_ast, s.data.es.message, tinfos)
		}
		.print_stmt {
			c.bake_resolve_comptime_expr(code_ast, s.data.print.expr, tinfos)
		}
		.for_stmt {
			c.bake_resolve_comptime_stmt(code_ast, s.data.for.init, tinfos)
			c.bake_resolve_comptime_expr(code_ast, s.data.for.cond, tinfos)
			c.bake_resolve_comptime_expr(code_ast, s.data.for.incr, tinfos)
			c.bake_resolve_comptime_stmt(code_ast, s.data.for.stmt_body, tinfos)
		}
		.context_push, .defer_stmt {
			c.bake_resolve_comptime_stmt(code_ast, s.data.defer.stmt_body, tinfos)
		}
		.comptime_stmt {
			if s.data.ct.ct_ident == .for {
				c.bake_resolve_comptime_for(code_ast, id, s, tinfos)
			} else if s.data.ct.ct_ident == .if {
				c.bake_resolve_comptime_if(code_ast, id, s, tinfos)
			} else {
				c.bake_resolve_comptime_stmt(code_ast, s.data.ct.stmt_body, tinfos)
			}
		}
		else {}
	}
}

// bake_resolve_comptime_for unwraps a `$for f in $typeof(T).fields { ... }` loop in a
// template body.
fn (c &Cat) bake_resolve_comptime_for(code_ast &ast.Ast, ct_id ast.StmtId, ct ast.Stmt, tinfos []BakeTInfo) {
	for_any := code_ast.stmt(ct.data.ct.stmt_body)
	if for_any.kind != .for_stmt {
		c.cat_error(code_ast, '`\$for` expects a for-in statement, got ${ast.stmt_type_name(for_any.kind)}'@error, ct.pos)
		return
	}
	iter := code_ast.expr(for_any.data.for.cond)
	if iter.kind != .member {
		c.cat_error(code_ast, '`\$for` expects `\$typeof(<T>).fields`/`.variants`/`.methods` as its iterable'@error, ct.pos)
		return
	}
	ct_left := code_ast.expr(iter.data.ident.left)
	if ct_left.kind != .comptime_expr || ct_left.data.ct.ct_ident != .typeof {
		c.cat_error(code_ast, '`\$for` expects `\$typeof(<T>).fields`/`.variants`/`.methods` as its iterable'@error, ct.pos)
		return
	}
	operand := c.bake_comptime_operand_ident(code_ast, ct_left.data.ct.left)
	tii := c.find_bake_tinfo(operand, tinfos)
	ti := if tii >= 0 {
		tinfos[tii].ti
	} else {
		c.comptime_typeof_tinfo(code_ast, ct_left) or {
			c.cat_error(code_ast, err.msg(), ct.pos)
			return
		}
	}
	body_ids := c.comptime_for_unroll(code_ast, ct, ti) or {
		if tii < 0 {
			c.free_tinfo(ti)
		}
		c.cat_error(code_ast, err.msg(), ct.pos)
		return
	}
	if tii < 0 {
		c.free_tinfo(ti)
	}
	c.facts.stats.comptime.for_stmt--
	if body_ids.len > 0 {
		for _, bid in body_ids {
			c.bake_resolve_comptime_stmt(code_ast, bid, tinfos)
		}
		code_ast.set_stmt(ct_id, ast.Stmt{
			kind: .block
			pos:  ct.pos
			data: ast.StmtData{
				block: ast.BlockData{
					is_scoped: false
					scope_id:  ct.data.ct.scope_id
					body:      body_ids
				}
			}
		})
	} else {
		body_ids.free()
		code_ast.set_stmt(ct_id, ast.Stmt{
			kind: .semicolon
			pos:  ct.pos
		})
	}
}

// bake_resolve_comptime_if evaluates a `$if` in a template body
fn (c &Cat) bake_resolve_comptime_if(code_ast &ast.Ast, ct_id ast.StmtId, ct ast.Stmt, tinfos []BakeTInfo) {
	expr_stmt := code_ast.stmt(ct.data.ct.stmt_body)
	if expr_stmt.kind != .expr_stmt {
		c.cat_error(code_ast, '`\$if` expects an if statement, got ${ast.stmt_type_name(expr_stmt.kind)}'@error, ct.pos)
		return
	}
	if_any := code_ast.expr(expr_stmt.data.es.expr)
	if if_any.kind != .if_expr {
		c.cat_error(code_ast, '`\$if` expects an if statement, got ${ast.expr_type_name(if_any.kind)}'@error, ct.pos)
		return
	}
	c.bake_eval_cond(code_ast, if_any.data.if.cond, tinfos)
	for _, ei in if_any.data.if.elseif {
		c.bake_eval_cond(code_ast, ei.cond, tinfos)
	}
	if code_ast.has_errors() {
		return
	}
	c.facts.stats.comptime.if_stmt--
	body_ids := c.comptime_if(code_ast, ct) or { return }
	for _, bid in body_ids {
		c.bake_resolve_comptime_stmt(code_ast, bid, tinfos)
	}
	if body_ids.len > 0 {
		code_ast.set_stmt(ct_id, ast.Stmt{
			kind: .block
			pos:  ct.pos
			data: ast.StmtData{
				block: ast.BlockData{
					is_scoped: false
					scope_id:  ct.data.ct.scope_id
					body:      body_ids
				}
			}
		})
	} else {
		body_ids.free()
		code_ast.set_stmt(ct_id, ast.Stmt{
			kind: .semicolon
			pos:  ct.pos
		})
	}
}

// bake_eval_cond resolves `$typeof`/`$sizeof`
fn (c &Cat) bake_eval_cond(code_ast &ast.Ast, cond ast.ExprId, tinfos []BakeTInfo) {
	c.comptime_resolve_const_expr_at(code_ast, cond)
	if code_ast.expr(cond).kind == .basic_lit {
		return
	}
	c.bake_resolve_comptime_expr(code_ast, cond, tinfos)
	pos := code_ast.expr(cond).pos
	sub_stats := stats_expr(code_ast, code_ast.expr(cond))
	result := false
	settled := false
	if v := c.bake_cond_value(code_ast, cond) {
		result = v
		settled = true
	} else {
		c.comptime_resolve_const_expr_at(code_ast, cond)
		reduced := code_ast.expr(cond)
		if reduced.kind == .basic_lit && reduced.data.lit.lit_kind == .bool {
			result = reduced.data.lit.value == 'true'
			settled = true
		}
	}
	if settled {
		c.facts.stats.minus(sub_stats)
		code_ast.set_expr(cond, ct_bool_lit(pos, result))
		return
	}
	// NOTE: in the middle of a bake, fn decls may call/refer unbaked template idents (or `cmp.*`)
	// And the module being baked *into* must not be rewritten by the eval either. So we do filtering and "juggling" here
	marked_key := ''
	if code_ast.kind == .module {
		if mk := c.facts.module_alias_for(code_ast.scope_id) {
			key := c.module_stats_key(mk)
			if key !in c.comptime_rewritten_modules {
				c.comptime_rewritten_modules[key] = true
				marked_key = key
			}
		}
	}

	saved_stats := c.facts.stats
	c.facts.stats = facts.Stats{}
	errors_before := code_ast.errors.len
	if code_ast != c.program_ast {
		// NOTE: port: the host evaluates on `c.program_ast`, the port points `code_ast` at it
		prog := c.program_ast
		prog_errors_before := prog.errors.len
		prog_cond := prog.copy_expr_from(code_ast, cond)
		c.facts.stats.add(stats_expr(prog, prog.expr(prog_cond)))
		result = c.bake_eval_on(prog, prog_cond)
		c.comptime_delete_expr(prog, prog_cond)
		// the evaluation errors are errors of the tree holding `cond`
		for prog.errors.len > prog_errors_before {
			code_ast.errors << prog.errors[prog_errors_before]
			prog.errors.delete(prog_errors_before)
		}
	} else {
		cond_copy := code_ast.copy_expr(cond)
		c.facts.stats.add(stats_expr(code_ast, code_ast.expr(cond_copy)))
		result = c.bake_eval_on(code_ast, cond_copy)
		c.comptime_delete_expr(code_ast, cond_copy)
	}

	eval_desugar := c.facts.stats.desugar
	c.facts.stats = saved_stats
	c.facts.stats.desugar.add(eval_desugar)
	if marked_key != '' {
		c.comptime_rewritten_modules.delete(marked_key)
	}
	if code_ast.errors.len > errors_before {
		return
	}
	c.facts.stats.minus(stats_expr(code_ast, code_ast.expr(cond)))
	code_ast.set_expr(cond, ct_bool_lit(pos, result))
}

// bake_eval_on evaluates `$if` condition `cond` with the declarations of the body `code_ast`
// points at.
fn (c &Cat) bake_eval_on(code_ast &ast.Ast, cond ast.ExprId) bool {
	target := code_ast
	eval_body := []ast.StmtId{cap: target.body.len, @allocator: code_ast.allocator}
	for _, sid in target.body {
		if !bake_eval_body_keeps(target, sid) {
			continue
		}
		cid := target.copy_stmt(sid)
		c.facts.stats.add(stats_stmt(target, target.stmt(cid)))
		eval_body << cid
	}
	saved_body := target.body
	target.body = eval_body
	result := c.comptime_if_eval_condition(target, cond, target.scope_id) or { false }
	target.body = saved_body
	for _, cid in eval_body {
		c.comptime_delete_stmt(target, cid)
	}
	eval_body.free()
	return result
}

// bake_eval_body_keeps returns `true` if top level statement `sid` joins the body a bake time
// `$if` condition is evaluated with (the host's `bake_filter_eval_body`): value declarations and
// types.
fn bake_eval_body_keeps(code_ast &ast.Ast, sid ast.StmtId) bool {
	s := code_ast.stmt(sid)
	if s.kind == .decl {
		return code_ast.expr(s.data.decl.value).kind != .fn_expr
	}
	return s.kind == .struct_decl || s.kind == .enum_decl || s.kind == .alias_decl || s.kind == .import_stmt
}

// bake_cond_value returns the value of a resolved `$if` condition, or `none`.
fn (c &Cat) bake_cond_value(code_ast &ast.Ast, id ast.ExprId) ?bool {
	if id == ast.c_nothing {
		return none
	}
	e := code_ast.expr(id)
	if e.kind == .basic_lit && e.data.lit.lit_kind == .bool {
		return e.data.lit.value == 'true'
	}
	if e.kind == .group {
		return c.bake_cond_value(code_ast, e.data.group.left)
	}
	if e.kind == .prefix && e.data.prefix.operator.kind == .not {
		if v := c.bake_cond_value(code_ast, e.data.prefix.right) {
			return !v
		}
		return none
	}
	if e.kind == .infix {
		k := e.data.infix.operator.kind
		if k == .and || k == .or {
			if l := c.bake_cond_value(code_ast, e.data.infix.left) {
				if r := c.bake_cond_value(code_ast, e.data.infix.right) {
					if k == .and {
						return l && r
					}
					return l || r
				}
			}
			return none
		}
		if k == .eq || k == .ne {
			if v := c.bake_fold_eq(code_ast, e.data.infix.left, e.data.infix.right) {
				if k == .eq {
					return v
				}
				return !v
			}
			return none
		}
	}
	return none
}

// bake_fold_eq folds `<left> == <right>` over literals and enum value references, or `none`.
fn (c &Cat) bake_fold_eq(code_ast &ast.Ast, left_id ast.ExprId, right_id ast.ExprId) ?bool {
	left := c.unwrap_group_expr(code_ast, left_id)
	right := c.unwrap_group_expr(code_ast, right_id)
	if left.kind == .basic_lit && right.kind == .basic_lit {
		if left.data.lit.lit_kind != right.data.lit.lit_kind {
			return none
		}
		return left.data.lit.value == right.data.lit.value
	}
	// `TypeInfoKind.struct == TypeInfoKind.map`-style enum value references
	if left.kind == .member && right.kind == .member {
		ll := code_ast.expr(left.data.ident.left)
		rl := code_ast.expr(right.data.ident.left)
		if ll.kind == .ident && rl.kind == .ident && ll.data.ident.value == rl.data.ident.value {
			t := c.facts.find_type(ll.data.ident.value, left.data.ident.scope_id)
			if t > 0 && c.types_reg.kind_of(c.types_reg.unwrap_alias(t)) == .enum_type {
				return left.data.ident.value == right.data.ident.value
			}
		}
	}
	return none
}

// unwrap_group_expr returns `id`'s expr with any `(...)` groups peeled.
fn (c &Cat) unwrap_group_expr(code_ast &ast.Ast, id ast.ExprId) ast.Expr {
	e := code_ast.expr(id)
	if e.kind == .group {
		return c.unwrap_group_expr(code_ast, e.data.group.left)
	}
	return e
}

// bake_resolve_comptime_expr resolves `$typeof`/`$sizeof`/`$offsetof` over the bound types.
fn (c &Cat) bake_resolve_comptime_expr(code_ast &ast.Ast, id ast.ExprId, tinfos []BakeTInfo) {
	if id == ast.c_nothing {
		return
	}
	e := code_ast.expr(id)
	match e.kind {
		.comptime_expr {
			ct_ident := e.data.ct.ct_ident
			if ct_ident != .sizeof && ct_ident != .typeof && ct_ident != .offsetof {
				return
			}
			if ct_ident == .offsetof {
				c.bake_resolve_offsetof_expr(code_ast, id, e, tinfos)
				return
			}
			operand := c.bake_comptime_operand_ident(code_ast, e.data.ct.left)
			tii := c.find_bake_tinfo(operand, tinfos)
			if tii >= 0 {
				if ct_ident == .sizeof {
					c.facts.stats.comptime.sizeof_expr--
					code_ast.set_expr(id, code_ast.expr(c.typeinfo_lit(code_ast, .integer, c.facts.intern('${tinfos[tii].ti.size}'@(c.allocator)), e.pos)))
				} else {
					c.facts.stats.comptime.typeof_expr--
					init_id := c.typeinfo_init_expr(code_ast, tinfos[tii].ti, e.pos)
					code_ast.set_expr(id, code_ast.expr(init_id))
					// NOTE: the init slot is now an orphan twin *sharing* the copy's children - mark
					// it, or a later delete of the copy leaves it with dead keys that pool walks
					// (e.g. `fill_union_or_struct_init_defaults`) would re-fill, unbalancing stats
					code_ast.set_expr(init_id, ast.Expr{
						kind: .mark
						pos:  e.pos
						data: ast.ExprData{
							mark: ast.MarkData{mark_kind: .deleted}
						}
					})
				}
				return
			}
			if ct_ident == .sizeof {
				resolved_id := c.comptime_expr_sizeof(code_ast, e) or {
					c.cat_error(code_ast, err.msg(), e.pos)
					return
				}
				code_ast.set_expr(id, code_ast.expr(resolved_id))
			} else {
				resolved_id := c.comptime_expr_typeof(code_ast, e) or {
					c.cat_error(code_ast, err.msg(), e.pos)
					return
				}
				code_ast.set_expr(id, code_ast.expr(resolved_id))
				code_ast.set_expr(resolved_id, ast.Expr{
					kind: .mark
					pos:  e.pos
					data: ast.ExprData{
						mark: ast.MarkData{mark_kind: .deleted}
					}
				})
			}
		}
		.member {
			// `$typeof(T).name`/`.size`/`.kind`/`.has_eq` to literal
			left := code_ast.expr(e.data.ident.left)
			if left.kind == .comptime_expr && left.data.ct.ct_ident == .typeof {
				operand := c.bake_comptime_operand_ident(code_ast, left.data.ct.left)
				tii := c.find_bake_tinfo(operand, tinfos)
				if tii >= 0 {
					ti := tinfos[tii].ti
					if e.data.ident.value == 'name' {
						c.facts.stats.comptime.typeof_expr--
						code_ast.set_expr(id, code_ast.expr(c.typeinfo_lit(code_ast, .string, ti.name, e.pos)))
						return
					}
					if e.data.ident.value == 'size' {
						c.facts.stats.comptime.typeof_expr--
						code_ast.set_expr(id, code_ast.expr(c.typeinfo_lit(code_ast, .integer, c.facts.intern('${ti.size}'@(c.allocator)), e.pos)))
						return
					}
					if e.data.ident.value == 'has_eq' {
						c.facts.stats.comptime.typeof_expr--
						code_ast.set_expr(id, code_ast.expr(c.typeinfo_lit(code_ast, .bool, c.facts.intern('${ti.has_eq}'@(c.allocator)), e.pos)))
						return
					}
					if e.data.ident.value == 'kind' {
						c.facts.stats.comptime.typeof_expr--
						kind_id := c.typeinfo_kind_expr(code_ast, ti.kind, e.pos)
						code_ast.set_expr(id, code_ast.expr(kind_id))
						code_ast.set_expr(kind_id, ast.Expr{
							kind: .mark
							pos:  e.pos
							data: ast.ExprData{
								mark: ast.MarkData{mark_kind: .deleted}
							}
						})
						return
					}
				}
			}
			c.bake_resolve_comptime_expr(code_ast, e.data.ident.left, tinfos)
			c.bake_resolve_comptime_expr(code_ast, e.data.ident.dyn_ident, tinfos)
		}
		.infix, .assign {
			c.bake_resolve_comptime_expr(code_ast, e.data.infix.left, tinfos)
			c.bake_resolve_comptime_expr(code_ast, e.data.infix.right, tinfos)
		}
		.prefix {
			c.bake_resolve_comptime_expr(code_ast, e.data.prefix.right, tinfos)
		}
		.call {
			c.bake_resolve_comptime_expr(code_ast, e.data.call.left, tinfos)
			for _, x in e.data.call.exprs {
				c.bake_resolve_comptime_expr(code_ast, x, tinfos)
			}
			c.bake_resolve_comptime_stmt(code_ast, e.data.call.or_block, tinfos)
		}
		.cast_expr, .group {
			c.bake_resolve_comptime_expr(code_ast, e.data.group.left, tinfos)
		}
		.index {
			c.bake_resolve_comptime_expr(code_ast, e.data.index.left, tinfos)
			c.bake_resolve_comptime_expr(code_ast, e.data.index.right, tinfos)
			c.bake_resolve_comptime_stmt(code_ast, e.data.index.or_block, tinfos)
		}
		.if_expr {
			c.bake_resolve_comptime_expr(code_ast, e.data.if.cond, tinfos)
			c.bake_resolve_comptime_stmt(code_ast, e.data.if.body, tinfos)
			for _, el in e.data.if.elseif {
				c.bake_resolve_comptime_expr(code_ast, el.cond, tinfos)
				c.bake_resolve_comptime_stmt(code_ast, el.body, tinfos)
			}
			c.bake_resolve_comptime_stmt(code_ast, e.data.if.else_id, tinfos)
		}
		.string_inter {
			for _, x in code_ast.sinter_data(e).exprs {
				c.bake_resolve_comptime_expr(code_ast, x, tinfos)
			}
			c.bake_resolve_comptime_expr(code_ast, code_ast.sinter_data(e).at_expr, tinfos)
		}
		.struct_init {
			for _, kv in e.data.struct_ini.kvs {
				c.bake_resolve_comptime_expr(code_ast, kv.value, tinfos)
			}
		}
		.array_init {
			for _, x in e.data.array_ini.exprs {
				c.bake_resolve_comptime_expr(code_ast, x, tinfos)
			}
			c.bake_resolve_comptime_expr(code_ast, e.data.array_ini.init_id, tinfos)
			c.bake_resolve_comptime_expr(code_ast, e.data.array_ini.cap_id, tinfos)
			c.bake_resolve_comptime_expr(code_ast, e.data.array_ini.len_id, tinfos)
			c.bake_resolve_comptime_expr(code_ast, e.data.array_ini.alloc_id, tinfos)
		}
		.map_init {
			for _, kv in e.data.map_ini.kvs {
				c.bake_resolve_comptime_expr(code_ast, kv.key, tinfos)
				c.bake_resolve_comptime_expr(code_ast, kv.value, tinfos)
			}
			c.bake_resolve_comptime_expr(code_ast, e.data.map_ini.alloc_id, tinfos)
		}
		.fn_expr {
			c.bake_resolve_comptime_stmt(code_ast, code_ast.fn_data(e).body, tinfos)
		}
		else {}
	}
}

// bake_resolve_offsetof_expr resolves an `$offsetof(<T>.<field>)` in a baked body.
fn (c &Cat) bake_resolve_offsetof_expr(code_ast &ast.Ast, id ast.ExprId, e ast.Expr, tinfos []BakeTInfo) {
	inner := c.unwrap_group_expr(code_ast, e.data.ct.left)
	if inner.kind != .member {
		return
	}
	left := code_ast.expr(inner.data.ident.left)
	if left.kind != .ident {
		return
	}
	tii := c.find_bake_tinfo(left.data.ident.value, tinfos)
	if tii < 0 {
		return
	}
	ti := tinfos[tii].ti
	for _, f in ti.fields {
		if f.name == inner.data.ident.value {
			c.facts.stats.comptime.offsetof_expr--
			code_ast.set_expr(id, code_ast.expr(c.typeinfo_lit(code_ast, .integer, c.facts.intern('${f.offset}'@(c.allocator)), e.pos)))
			return
		}
	}
	c.cat_error(code_ast, '`\$offsetof`: "${ti.name}" has no field "${inner.data.ident.value}"'@error, e.pos)
}

// HACK: this is a bit *meh* but it works for now...
// bake_apply_modify_reassignments applies static `T = <TypeIdent>` reassignments found at the
// top level of a `$modify` block (evaluated against the *template* AST, before instantiation).
fn (c &Cat) bake_apply_modify_reassignments(src &ast.Ast, modify_id ast.StmtId, bindings #[string]types.TypeId, scope_id string) {
	block := src.stmt(modify_id)
	if block.kind != .block {
		return
	}
	for _, child in block.data.block.body {
		st := src.stmt(child)
		if st.kind != .expr_stmt {
			continue
		}
		e := src.expr(st.data.es.expr)
		if e.kind != .assign {
			continue
		}
		left := src.expr(e.data.infix.left)
		right := src.expr(e.data.infix.right)
		if left.kind != .ident || right.kind != .ident {
			continue
		}
		if left.data.ident.value !in bindings
			|| !(w.is_type_ident(right.data.ident.value) || w.is_primitive_type_ident(right.data.ident.value)) {
			continue
		}
		resolved := c.types_reg.add_deferred('', right.data.ident.value, 0)
		if w.is_primitive_type_ident(right.data.ident.value) {
			prim := types.prim_from_ident(right.data.ident.value)
			if prim != types.Prim.unknown {
				resolved = c.types_reg.add_primitive(prim)
			}
		} else {
			resolved = c.bake_concrete(resolved, scope_id)
		}
		bindings[left.data.ident.value] = resolved
	}
}

// TODO: all this $modify logic could be better...
// bake_strip_modify_errors recursively deletes `$error` statements from a `$modify` block and
// returns the first message found. `$error` in `$modify` is reported when the block returns `false`.
fn (c &Cat) bake_strip_modify_errors(code_ast &ast.Ast, stmt_id ast.StmtId, msg_in string) string {
	error_msg := msg_in
	if stmt_id == ast.c_nothing {
		return error_msg
	}
	st := code_ast.stmt(stmt_id)
	if st.kind == .comptime_stmt {
		if st.data.ct.ct_ident == .error {
			if error_msg == '' {
				inner := code_ast.stmt(st.data.ct.stmt_body)
				if inner.kind == .expr_stmt {
					inner_expr := code_ast.expr(inner.data.es.expr)
					err_expr := if inner_expr.kind == .group { inner_expr.data.group.left } else { inner.data.es.expr }
					if msg := c.comptime_expr_text(code_ast, err_expr, st.pos) {
						error_msg = msg
					}
				}
			}
			c.comptime_delete_stmt(code_ast, stmt_id)
		}
	} else if st.kind == .block {
		kept := []ast.StmtId{cap: st.data.block.body.len, @allocator: code_ast.allocator}
		for _, child in st.data.block.body {
			error_msg = c.bake_strip_modify_errors(code_ast, child, error_msg)
			if code_ast.stmt(child).kind != .mark {
				kept << child
			}
		}
		b := code_ast.stmt(stmt_id)
		b.data.block.body = kept
		code_ast.set_stmt(stmt_id, b)
	} else if st.kind == .expr_stmt {
		e := code_ast.expr(st.data.es.expr)
		if e.kind == .if_expr {
			error_msg = c.bake_strip_modify_errors(code_ast, e.data.if.body, error_msg)
			for _, elif in e.data.if.elseif {
				error_msg = c.bake_strip_modify_errors(code_ast, elif.body, error_msg)
			}
			error_msg = c.bake_strip_modify_errors(code_ast, e.data.if.else_id, error_msg)
		}
	} else if st.kind == .for_stmt {
		error_msg = c.bake_strip_modify_errors(code_ast, st.data.for.stmt_body, error_msg)
	}
	return error_msg
}

// bake_eval_modify evaluate (like $run) `$modify` block in a comptime VM.
// The block *must* produce a `bool`.
fn (c &Cat) bake_eval_modify(code_ast &ast.Ast, pm PendingModify) {
	// Strip already applied static reassignments and collect `$error` messages
	error_msg := c.bake_strip_modify_errors(code_ast, pm.modify_body, pm.error_msg)
	block := code_ast.stmt(pm.modify_body)
	fn_ident := c.facts.intern('${w.c_poly_modify_fn_prefix}${pm.err.mangled}'@(c.allocator))
	if block.kind == .block {
		kept := []ast.StmtId{cap: block.data.block.body.len, @allocator: code_ast.allocator}
		for _, child in block.data.block.body {
			st := code_ast.stmt(child)
			if st.kind == .mark {
				continue
			}
			if st.kind == .expr_stmt {
				e := code_ast.expr(st.data.es.expr)
				if e.kind == .assign {
					left := code_ast.expr(e.data.infix.left)
					right := code_ast.expr(e.data.infix.right)
					if left.kind == .ident && right.kind == .ident
						&& (w.is_type_ident(left.data.ident.value) || w.is_primitive_type_ident(left.data.ident.value))
						&& (w.is_type_ident(right.data.ident.value) || w.is_primitive_type_ident(right.data.ident.value)) {
						// `T = <type>` reassignment already applied
						c.comptime_delete_stmt(code_ast, child)
						continue
					}
				}
			}
			kept << child
		}
		b := code_ast.stmt(pm.modify_body)
		b.data.block.body = kept
		b.data.block.is_scoped = false
		b.data.block.scope_id = c.facts.intern('${code_ast.scope_id}.${fn_ident}'@(c.allocator))
		code_ast.set_stmt(pm.modify_body, b)
	}

	fn_id := code_ast.make_expr(ast.Expr{
		kind: .fn_expr
		pos:  pm.err.pos
		data: ast.ExprData{
			fn: code_ast.add_fn_data(ast.FnExprData{
				value:      fn_ident
				scope_id:   code_ast.scope_id
				body:       pm.modify_body
				return_tid: c.types_reg.add_primitive(.bool)
			})
		}
	})
	decl_id := code_ast.make_stmt(ast.Stmt{
		kind: .decl
		pos:  pm.err.pos
		data: ast.StmtData{
			decl: ast.DeclData{
				ident:    fn_ident
				scope_id: code_ast.scope_id
				value:    fn_id
			}
		}
	})
	code_ast.body << decl_id
	single := []ast.StmtId{cap: 1, @allocator: code_ast.allocator}
	single << decl_id
	errors_before := code_ast.errors.len
	c.resolve_types_in(code_ast, single, code_ast.scope_id)
	single.free()
	if code_ast.errors.len > errors_before {
		c.bake_eval_modify_error(code_ast, pm, errors_before)
		return
	}

	callee := code_ast.make_expr(ast.Expr{
		kind: .ident
		pos:  pm.err.pos
		data: ast.ExprData{
			ident: ast.IdentData{
				value:    fn_ident
				scope_id: code_ast.scope_id
			}
		}
	})
	call_id := code_ast.make_expr(ast.Expr{
		kind: .call
		pos:  pm.err.pos
		data: ast.ExprData{
			call: ast.CallData{
				left:     callee
				scope_id: code_ast.scope_id
			}
		}
	})

	// NOTE: port: the host hands `comptime_expr_run` an `ast.CompTimeExpr` value, the port the node
	run_id := code_ast.make_expr(ast.Expr{
		kind: .comptime_expr
		pos:  pm.err.pos
		data: ast.ExprData{
			ct: ast.ComptimeExprData{
				ct_ident: .run
				left:     call_id
			}
		}
	})
	c.facts.stats.comptime.run_expr++
	c.comptime_expr_run(code_ast, run_id, code_ast.expr(run_id), '')
	if code_ast.errors.len > errors_before {
		c.bake_eval_modify_error(code_ast, pm, errors_before)
		return
	}
	lit := code_ast.expr(run_id)
	accepted := lit.kind == .basic_lit && lit.data.lit.lit_kind == .bool && lit.data.lit.value == 'true'

	// Remove the temporary eval fn again
	c.comptime_delete_stmt(code_ast, decl_id)
	for i, sid in code_ast.body {
		if sid == decl_id {
			code_ast.body.delete(i)
			break
		}
	}

	e := if !accepted {
		BakeError{
			kind:    .modify_reject
			fqi:     pm.err.fqi
			mangled: pm.err.mangled
			msg:     error_msg
			pos:     pm.err.pos
		}
	} else {
		// `$modify` accepted type input. Error must be from the deferred body
		pm.err
	}
	if e.kind != .none {
		c.cat_error(code_ast, e.text(), e.pos)
	}
}

// bake_eval_modify_error reports the errors from `errors_before` on as a `$modify` evaluation
// error of `pm`.
fn (c &Cat) bake_eval_modify_error(code_ast &ast.Ast, pm PendingModify, errors_before int) {
	e := BakeError{
		kind:    .modify_eval
		fqi:     pm.err.fqi
		mangled: pm.err.mangled
		msg:     code_ast.errors[errors_before].text
		pos:     pm.err.pos
	}
	for code_ast.errors.len > errors_before {
		code_ast.errors.delete(code_ast.errors.len - 1)
	}
	c.cat_error(code_ast, e.text(), e.pos)
}

fn (c &Cat) bake_is_literal_arg(code_ast &ast.Ast, scope_id string, arg ast.ExprId) bool {
	e := code_ast.expr(arg)
	if e.kind == .enum_value {
		return true
	}
	at := c.infer.infer_type_from_expr(code_ast, scope_id, arg) or { return false }
	rec := c.types_reg.get(c.facts.resolve_type(at, scope_id, ptr: false))
	return rec.kind == .primitive && rec.refs == 0 && rec.data.prim.prim in [3]types.Prim{.untyped_int, .untyped_float, .untyped_rune}
}

fn (c &Cat) bake_is_number_tid(tid types.TypeId) bool {
	if tid <= 0 {
		return false
	}
	rec := c.types_reg.get(tid)
	return rec.kind == .primitive && rec.refs == 0 && types.prim_is_number(rec.data.prim.prim)
}
