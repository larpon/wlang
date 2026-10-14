// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// The declaration set a compile time unit reaches. Port of `cat/comptime_reach.v`.
// A `$run` call, or a `$if` condition, only needs the top level declarations it actually
// touches - copying the whole body per evaluation is what made a CAT side `$if` condition
// runner exhaust the compiler's arena.
$import w
$import w.ast
$import w.types

// ReachRefs are the idents, method names and local names one node refers to.
struct ReachRefs {
	idents  #[string]bool
	methods #[string]bool
	locals  #[string]bool
	// NOTE: port: interned types let a `&Node` field point back at its own record, the host's walk can not loop
	tids    #[types.TypeId]bool
}

// ReachIndex indexes the top level body by what a reference can name.
struct ReachIndex {
	decls   #[string]ast.StmtId
	types   #[string]ast.StmtId
	methods #[string][]ast.StmtId
	by_name #[string][]ast.StmtId
	roots   []ast.StmtId
}

// ReachQueue is the work list of statements still to walk.
struct ReachQueue {
	queue          []ast.StmtId
	queued_idents  #[string]bool
	queued_methods #[string]bool
	visited_poly   #[string]bool // template fqi -> template has been visited already
}

// make_reach_refs returns an empty `ReachRefs` allocated via `al`.
fn (c &Cat) make_reach_refs() ReachRefs {
	return ReachRefs{
		idents:  #[string]bool{@allocator: c.allocator}
		methods: #[string]bool{@allocator: c.allocator}
		locals:  #[string]bool{@allocator: c.allocator}
		tids:    #[types.TypeId]bool{@allocator: c.allocator}
	}
}

// free frees the reference sets.
fn (r &ReachRefs) free() {
	r.idents.free()
	r.methods.free()
	r.locals.free()
	r.tids.free()
}

// comptime_reachable_body returns the top level statements invovled in `$run` or `$if`.
fn (c &Cat) comptime_reachable_body(code_ast &ast.Ast, run_call_expr_id ast.ExprId, seed_stmts []ast.StmtId, fn_ident string, const_ident string) ![]ast.StmtId {
	index := c.comptime_reach_index_body(code_ast)
	kept := #[int]bool{@allocator: c.allocator}
	rq := ReachQueue{
		queue:          []ast.StmtId{cap: 32, @allocator: code_ast.allocator}
		queued_idents:  #[string]bool{@allocator: c.allocator}
		queued_methods: #[string]bool{@allocator: c.allocator}
		visited_poly:   #[string]bool{@allocator: c.allocator}
	}
	seed := c.make_reach_refs()
	c.comptime_reach_expr(code_ast, run_call_expr_id, &seed)
	for _, sid in seed_stmts {
		c.comptime_reach_stmt(code_ast, sid, &seed)
	}
	for _, sid in index.roots {
		kept[sid] = true
		c.comptime_reach_stmt(code_ast, sid, &seed)
	}
	c.comptime_reach_enqueue(index, seed, &rq)
	seed.free()

	for rq.queue.len > 0 {
		sid := rq.queue.pop()
		if sid in kept {
			continue
		}
		kept[sid] = true
		refs := c.make_reach_refs()
		c.comptime_reach_stmt(code_ast, sid, &refs)
		c.comptime_reach_enqueue(index, refs, &rq)
		refs.free()
		stmt := code_ast.stmt(sid)
		ident := if stmt.kind == .struct_decl {
			stmt.data.struct_decl.ident
		} else if stmt.kind == .enum_decl {
			stmt.data.enum_decl.ident
		} else if stmt.kind == .alias_decl {
			stmt.data.alias_decl.ident
		} else {
			''
		}
		if ident != '' && ident in index.methods {
			for _, msid in index.methods[ident] {
				rq.queue << msid
			}
		}
	}

	// TODO: this should be fixed at some point
	// `comptime_bake_poly` bakes pending poly instances *into* the throwaway program.
	// The baked/produced decls are needed even when nothing use them.
	inst_refs := c.make_reach_refs()
	for _, inst in c.decls.poly_instances {
		for _, arg in inst.args {
			c.comptime_reach_type(code_ast, arg, &inst_refs)
		}
	}
	type_queue := []string{cap: inst_refs.idents.len, @allocator: c.allocator}
	for ident, _ in inst_refs.idents {
		type_queue << ident
	}
	inst_refs.free()
	types_seen := #[string]bool{@allocator: c.allocator}
	for type_queue.len > 0 {
		ident := type_queue.pop()
		if ident in types_seen {
			continue
		}
		types_seen[ident] = true
		if ident !in index.types {
			continue
		}
		sid := index.types[ident]
		if sid in kept {
			continue
		}
		kept[sid] = true
		trefs := c.make_reach_refs()
		c.comptime_reach_stmt(code_ast, sid, &trefs)
		for tident, _ in trefs.idents {
			type_queue << tident
		}
		trefs.free()
	}
	types_seen.free()
	type_queue.free()

	if const_ident != '' && const_ident in rq.queued_idents {
		kept.free()
		rq.queue.free()
		rq.queued_idents.free()
		rq.queued_methods.free()
		rq.visited_poly.free()
		c.comptime_reach_index_free(index)
		return error('compile time `\$run` function "${fn_ident}" depend on constant "${const_ident}" it produces'@error)
	}

	out := []ast.StmtId{cap: kept.len, @allocator: code_ast.allocator}
	for _, sid in code_ast.body {
		if sid in kept {
			out << sid
		}
	}
	kept.free()
	rq.queue.free()
	rq.queued_idents.free()
	rq.queued_methods.free()
	rq.visited_poly.free()
	c.comptime_reach_index_free(index)
	return out
}

// comptime_reach_enqueue queues every statement `refs` can name.
fn (c &Cat) comptime_reach_enqueue(index ReachIndex, refs ReachRefs, rq &ReachQueue) {
	for ident, _ in refs.idents {
		if ident in rq.queued_idents {
			continue
		}
		rq.queued_idents[ident] = true
		if ident in index.decls {
			rq.queue << index.decls[ident]
		}
		if ident in index.types {
			rq.queue << index.types[ident]
		}
		c.comptime_reach_poly(index, ident, rq)
	}
	for name, _ in refs.methods {
		if name in rq.queued_methods {
			continue
		}
		rq.queued_methods[name] = true
		if name in index.by_name {
			for _, sid in index.by_name[name] {
				rq.queue << sid
			}
		}
		c.comptime_reach_poly(index, name, rq)
	}
}

// comptime_reach_poly walks `ident` of every polymorphic template, to figure out what should
// actually be baked for a specific compile time unit.
fn (c &Cat) comptime_reach_poly(index ReachIndex, ident string, rq &ReachQueue) {
	if ident in c.decls.poly_template_idents {
		for fqi, tmpl in c.decls.poly_templates {
			if tmpl.ident != ident || fqi in rq.visited_poly {
				continue
			}
			rq.visited_poly[fqi] = true
			refs := c.make_reach_refs()
			c.comptime_reach_stmt(tmpl.src, tmpl.decl_id, &refs)
			c.comptime_reach_enqueue(index, refs, rq)
			refs.free()
		}
	}
	for fqi, pt in c.decls.poly_types {
		if pt.ident != ident || fqi in rq.visited_poly {
			continue
		}
		rq.visited_poly[fqi] = true
		refs := c.make_reach_refs()
		c.comptime_reach_stmt(pt.src, pt.decl_id, &refs)
		c.comptime_reach_enqueue(index, refs, rq)
		refs.free()
	}
}

// comptime_reach_index_body indexes `code_ast`'s top level body by declaration name.
fn (c &Cat) comptime_reach_index_body(code_ast &ast.Ast) ReachIndex {
	index := ReachIndex{
		decls:   #[string]ast.StmtId{@allocator: c.allocator}
		types:   #[string]ast.StmtId{@allocator: c.allocator}
		methods: #[string][]ast.StmtId{@allocator: code_ast.allocator}
		by_name: #[string][]ast.StmtId{@allocator: code_ast.allocator}
		roots:   []ast.StmtId{cap: 16, @allocator: code_ast.allocator}
	}
	for _, sid in code_ast.body {
		st := code_ast.stmt(sid)
		if is_runtime_only_stmt(code_ast, sid) {
			continue
		}
		if st.kind == .decl {
			if st.data.decl.ident == w.c_main_fn_ident {
				continue
			}
			value := code_ast.expr(st.data.decl.value)
			if value.kind == .fn_expr && value.data.fn_.is_method {
				if value.data.fn_.params.len > 0 {
					recv := c.comptime_reach_receiver_ident(value.data.fn_.params[0].tid)
					c.reach_index_append(index.methods, recv, sid)
				}
				c.reach_index_append(index.by_name, value.data.fn_.value, sid)
				continue
			}
			if st.data.decl.ident !in index.decls {
				index.decls[st.data.decl.ident] = sid
			}
			continue
		}
		if st.kind == .struct_decl {
			if st.data.struct_decl.ident !in index.types {
				index.types[st.data.struct_decl.ident] = sid
			}
			continue
		}
		if st.kind == .enum_decl {
			if st.data.enum_decl.ident !in index.types {
				index.types[st.data.enum_decl.ident] = sid
			}
			continue
		}
		if st.kind == .alias_decl {
			if st.data.alias_decl.ident !in index.types {
				index.types[st.data.alias_decl.ident] = sid
			}
			continue
		}
		index.roots << sid
	}
	return index
}

// reach_index_append appends `sid` to the statement list `key` names.
fn (c &Cat) reach_index_append(m #[string][]ast.StmtId, key string, sid ast.StmtId) {
	if key in m {
		list := m[key]
		list << sid
		m[key] = list
		return
	}
	list := []ast.StmtId{cap: 2, @allocator: c.allocator}
	list << sid
	m[key] = list
}

// comptime_reach_index_free frees the index.
fn (c &Cat) comptime_reach_index_free(index ReachIndex) {
	for _, list in index.methods {
		list.free()
	}
	for _, list in index.by_name {
		list.free()
	}
	index.decls.free()
	index.types.free()
	index.methods.free()
	index.by_name.free()
	index.roots.free()
}

// comptime_reach_receiver_ident returns the type ident a method receiver names, the host's
// `Type.method_receiver_ident`: a `&` primitive or `&void` keeps its `&`, everything else
// answers for the base type.
fn (c &Cat) comptime_reach_receiver_ident(tid types.TypeId) string {
	rec := c.types_reg.get(tid)
	if rec.refs > 0 && (rec.kind == .primitive || rec.kind == .void_type) {
		return c.types_reg.ident(tid)
	}
	return c.types_reg.ident(c.types_reg.with_refs(tid, 0))
}

// comptime_reach_stmt collects what statement `sid` refers to into `refs`.
fn (c &Cat) comptime_reach_stmt(code_ast &ast.Ast, sid ast.StmtId, refs &ReachRefs) {
	if sid == ast.c_nothing {
		return
	}
	st := code_ast.stmt(sid)
	if st.kind == .assert_stmt {
		c.comptime_reach_expr(code_ast, st.data.es.expr, refs)
		c.comptime_reach_expr(code_ast, st.data.es.message, refs)
		return
	}
	if st.kind == .print_stmt {
		c.comptime_reach_expr(code_ast, st.data.print.expr, refs)
		return
	}
	if st.kind == .block {
		for _, s in st.data.block.body {
			c.comptime_reach_stmt(code_ast, s, refs)
		}
		return
	}
	if st.kind == .expr_stmt || st.kind == .return_stmt {
		c.comptime_reach_expr(code_ast, st.data.es.expr, refs)
		return
	}
	if st.kind == .decl {
		c.comptime_reach_type(code_ast, st.data.decl.type_hint_tid, refs)
		if st.data.decl.foreign_lib != '' {
			refs.idents[st.data.decl.foreign_lib] = true
		}
		c.comptime_reach_expr(code_ast, st.data.decl.value, refs)
		refs.locals[st.data.decl.ident] = true
		return
	}
	if st.kind == .for_stmt {
		c.comptime_reach_stmt(code_ast, st.data.for_.init, refs)
		for _, s in st.data.for_.prelude {
			c.comptime_reach_stmt(code_ast, s, refs)
		}
		if st.data.for_.ident != '' {
			refs.locals[st.data.for_.ident] = true
		}
		if st.data.for_.key_ident != '' {
			refs.locals[st.data.for_.key_ident] = true
		}
		c.comptime_reach_expr(code_ast, st.data.for_.cond, refs)
		c.comptime_reach_expr(code_ast, st.data.for_.incr, refs)
		c.comptime_reach_stmt(code_ast, st.data.for_.stmt_body, refs)
		return
	}
	if st.kind == .struct_decl {
		for _, field in st.data.struct_decl.struct_fields {
			c.comptime_reach_type(code_ast, field.tid, refs)
			c.comptime_reach_expr(code_ast, field.default_id, refs)
		}
		return
	}
	if st.kind == .enum_decl {
		for _, field in st.data.enum_decl.enum_fields {
			c.comptime_reach_expr(code_ast, field.value_id, refs)
		}
		return
	}
	if st.kind == .alias_decl {
		c.comptime_reach_type(code_ast, st.data.alias_decl.target_tid, refs)
		return
	}
	if st.kind == .comptime_stmt {
		c.comptime_reach_stmt(code_ast, st.data.ct.stmt_body, refs)
		return
	}
	if st.kind == .context_push || st.kind == .defer_stmt {
		c.comptime_reach_stmt(code_ast, st.data.defer_.stmt_body, refs)
		return
	}
	// error_stmt, break_stmt, continue_stmt, semicolon, c_block, import_stmt, mark: nothing
}

// comptime_reach_expr collects what expression `eid` refers to into `refs`.
fn (c &Cat) comptime_reach_expr(code_ast &ast.Ast, eid ast.ExprId, refs &ReachRefs) {
	if eid == ast.c_nothing {
		return
	}
	e := code_ast.expr(eid)
	if e.kind == .string_inter {
		for _, id in e.data.sinter.exprs {
			c.comptime_reach_expr(code_ast, id, refs)
		}
		c.comptime_reach_expr(code_ast, e.data.sinter.at_expr, refs)
		return
	}
	if e.kind == .struct_init {
		refs.idents[e.data.struct_ini.value] = true
		for _, arg in e.data.struct_ini.poly_args {
			c.comptime_reach_type(code_ast, arg, refs)
		}
		for _, kv in e.data.struct_ini.kvs {
			c.comptime_reach_expr(code_ast, kv.value, refs)
		}
		return
	}
	if e.kind == .array_init {
		c.comptime_reach_type(code_ast, e.data.array_ini.tid, refs)
		for _, id in e.data.array_ini.exprs {
			c.comptime_reach_expr(code_ast, id, refs)
		}
		c.comptime_reach_expr(code_ast, e.data.array_ini.init_id, refs)
		c.comptime_reach_expr(code_ast, e.data.array_ini.cap_id, refs)
		c.comptime_reach_expr(code_ast, e.data.array_ini.len_id, refs)
		c.comptime_reach_expr(code_ast, e.data.array_ini.alloc_id, refs)
		return
	}
	if e.kind == .map_init {
		c.comptime_reach_type(code_ast, e.data.map_ini.key_tid, refs)
		c.comptime_reach_type(code_ast, e.data.map_ini.value_tid, refs)
		for _, kv in e.data.map_ini.kvs {
			c.comptime_reach_expr(code_ast, kv.key, refs)
			c.comptime_reach_expr(code_ast, kv.value, refs)
		}
		c.comptime_reach_expr(code_ast, e.data.map_ini.alloc_id, refs)
		return
	}
	if e.kind == .ident {
		if e.data.ident.value !in refs.locals {
			refs.idents[e.data.ident.value] = true
		}
		return
	}
	if e.kind == .infix || e.kind == .assign {
		c.comptime_reach_expr(code_ast, e.data.infix.left, refs)
		c.comptime_reach_expr(code_ast, e.data.infix.right, refs)
		return
	}
	if e.kind == .prefix {
		c.comptime_reach_expr(code_ast, e.data.prefix.right, refs)
		return
	}
	if e.kind == .call {
		c.comptime_reach_expr(code_ast, e.data.call.left, refs)
		for _, arg in e.data.call.exprs {
			c.comptime_reach_expr(code_ast, arg, refs)
		}
		c.comptime_reach_stmt(code_ast, e.data.call.or_block, refs)
		for _, arg in e.data.call.poly_args {
			c.comptime_reach_type(code_ast, arg, refs)
		}
		c.comptime_reach_type(code_ast, e.data.call.thread_tid, refs)
		return
	}
	if e.kind == .index {
		c.comptime_reach_expr(code_ast, e.data.index.left, refs)
		c.comptime_reach_expr(code_ast, e.data.index.right, refs)
		c.comptime_reach_stmt(code_ast, e.data.index.or_block, refs)
		return
	}
	if e.kind == .member {
		refs.methods[e.data.ident.value] = true
		c.comptime_reach_expr(code_ast, e.data.ident.left, refs)
		c.comptime_reach_expr(code_ast, e.data.ident.dyn_ident, refs)
		return
	}
	if e.kind == .group || e.kind == .cast_expr {
		c.comptime_reach_type(code_ast, e.data.group.tid, refs)
		c.comptime_reach_expr(code_ast, e.data.group.left, refs)
		return
	}
	if e.kind == .fn_expr {
		for _, param in e.data.fn_.params {
			refs.locals[param.ident] = true
			c.comptime_reach_type(code_ast, param.tid, refs)
		}
		c.comptime_reach_type(code_ast, e.data.fn_.return_tid, refs)
		if e.data.fn_.foreign_lib != '' {
			refs.idents[e.data.fn_.foreign_lib] = true
		}
		c.comptime_reach_stmt(code_ast, e.data.fn_.modify_body, refs)
		c.comptime_reach_stmt(code_ast, e.data.fn_.body, refs)
		return
	}
	if e.kind == .comptime_expr {
		c.comptime_reach_expr(code_ast, e.data.ct.left, refs)
		for _, arg in e.data.ct.poly_args {
			c.comptime_reach_type(code_ast, arg, refs)
		}
		return
	}
	if e.kind == .if_expr {
		c.comptime_reach_expr(code_ast, e.data.if_.match_expr, refs)
		if e.data.if_.unwrap_ident != '' {
			refs.locals[e.data.if_.unwrap_ident] = true
		}
		c.comptime_reach_expr(code_ast, e.data.if_.cond, refs)
		c.comptime_reach_stmt(code_ast, e.data.if_.body, refs)
		for _, ei in e.data.if_.elseif {
			for _, s in ei.prelude {
				c.comptime_reach_stmt(code_ast, s, refs)
			}
			c.comptime_reach_expr(code_ast, ei.cond, refs)
			c.comptime_reach_stmt(code_ast, ei.body, refs)
		}
		c.comptime_reach_stmt(code_ast, e.data.if_.else_id, refs)
		return
	}
	// error_expr, nil_lit, basic_lit, context_expr, enum_value, comptime_const, mark: nothing
}

// comptime_reach_type collects what type `tid` refers to into `refs`.
fn (c &Cat) comptime_reach_type(code_ast &ast.Ast, tid types.TypeId, refs &ReachRefs) {
	if tid <= 0 || tid in refs.tids {
		return
	}
	refs.tids[tid] = true
	rec := c.types_reg.get(tid)
	if rec.kind == .tref {
		refs.idents[rec.data.named.ident] = true
		return
	}
	if rec.kind == .deferred {
		refs.idents[rec.data.named.ident] = true
		for _, arg in rec.data.named.poly_args {
			c.comptime_reach_type(code_ast, arg, refs)
		}
		return
	}
	if rec.kind == .array || rec.kind == .option || rec.kind == .result {
		c.comptime_reach_type(code_ast, rec.data.wrap.value_type, refs)
		return
	}
	if rec.kind == .fixed_array {
		c.comptime_reach_type(code_ast, rec.data.fa.value_type, refs)
		c.comptime_reach_expr(code_ast, rec.data.fa.len_expr, refs)
		return
	}
	if rec.kind == .fn_type {
		for _, param in rec.data.fnt.params {
			c.comptime_reach_type(code_ast, param.tid, refs)
		}
		c.comptime_reach_type(code_ast, rec.data.fnt.return_type, refs)
		return
	}
	if rec.kind == .map_type {
		c.comptime_reach_type(code_ast, rec.data.mp.key_type, refs)
		c.comptime_reach_type(code_ast, rec.data.mp.value_type, refs)
		return
	}
	if rec.kind == .struct_type || rec.kind == .union_type {
		refs.idents[rec.data.st.ident] = true
		for _, field in rec.data.st.fields {
			c.comptime_reach_type(code_ast, field.tid, refs)
		}
		return
	}
	if rec.kind == .enum_type {
		refs.idents[rec.data.en.ident] = true
		return
	}
	if rec.kind == .alias_type {
		refs.idents[rec.data.al.ident] = true
		c.comptime_reach_type(code_ast, rec.data.al.value_type, refs)
		return
	}
	if rec.kind == .poly_value {
		c.comptime_reach_expr(code_ast, rec.data.poly.expr, refs)
		return
	}
	// err, nil_type, void_type, primitive, string_type, rune_type, ffi_lib, poly_param: nothing
}

struct ModuleReachMethod {
	sid  ast.StmtId
	name string
	recv string
}

struct ModuleReachIndex {
	fns     #[string]ast.StmtId
	types   #[string]ast.StmtId
	methods []ModuleReachMethod
}

struct ModuleReachQueue {
	kept          #[string][]bool
	queue         []ModuleReachItem
	reached_types #[string]bool
	method_names  #[string]bool
}

struct ModuleReachItem {
	mod_alias string
	sid       ast.StmtId
}

// comptime_reachable_module_fns returns the module fn and method decls a comptime compile of `run_ast` reaches.
// Key: module alias -> decl stmt ids. A method is reached if its name is used and its receiver type is reached.
// NOTE: port: the kept decls are flags indexed by stmt id, not a map of maps
fn (c &Cat) comptime_reachable_module_fns(run_ast &ast.Ast) #[string][]bool {
	al := c.allocator
	indexes := #[string]ModuleReachIndex{@allocator: al}
	for mod_alias, m in c.facts.modules {
		mod_ast := m.code_ast
		index := ModuleReachIndex{
			fns:     #[string]ast.StmtId{@allocator: al}
			types:   #[string]ast.StmtId{@allocator: al}
			methods: []ModuleReachMethod{@allocator: al}
		}
		for _, sid in mod_ast.body {
			st := mod_ast.stmt(sid)
			if st.kind == .decl {
				value := mod_ast.expr(st.data.decl.value)
				if value.kind == .fn_expr {
					if value.data.fn_.is_method {
						if value.data.fn_.params.len > 0 {
							index.methods << ModuleReachMethod{
								sid:  sid
								name: value.data.fn_.value
								recv: reach_base_ident(c.comptime_reach_receiver_ident(value.data.fn_.params[0].tid))
							}
						}
					} else {
						index.fns[st.data.decl.ident] = sid
					}
				}
			} else if st.kind == .struct_decl {
				index.types[st.data.struct_decl.ident] = sid
			} else if st.kind == .enum_decl {
				index.types[st.data.enum_decl.ident] = sid
			} else if st.kind == .alias_decl {
				index.types[st.data.alias_decl.ident] = sid
			}
		}
		indexes[mod_alias] = index
	}
	mq := ModuleReachQueue{
		kept:          #[string][]bool{@allocator: al}
		queue:         []ModuleReachItem{@allocator: al}
		reached_types: #[string]bool{@allocator: al}
		method_names:  #[string]bool{@allocator: al}
	}
	refs := c.make_reach_refs()
	for _, sid in run_ast.body {
		c.comptime_reach_stmt(run_ast, sid, &refs)
	}
	c.module_reach_refs(indexes, '', refs, &mq)
	refs.free()
	// Module globals are compiled anyway, the fns their initializers call are reached
	for mod_alias, m in c.facts.modules {
		mod_ast := m.code_ast
		for _, sid in mod_ast.body {
			st := mod_ast.stmt(sid)
			if st.kind == .decl && mod_ast.expr(st.data.decl.value).kind != .fn_expr {
				grefs := c.make_reach_refs()
				c.comptime_reach_stmt(mod_ast, sid, &grefs)
				c.module_reach_refs(indexes, mod_alias, grefs, &mq)
				grefs.free()
			}
		}
	}
	for mq.queue.len > 0 {
		item := mq.queue.pop()
		if item.mod_alias !in c.facts.modules {
			continue
		}
		m := c.facts.modules[item.mod_alias]
		mod_ast := m.code_ast
		irefs := c.make_reach_refs()
		c.comptime_reach_stmt(mod_ast, item.sid, &irefs)
		c.module_reach_refs(indexes, item.mod_alias, irefs, &mq)
		irefs.free()
	}
	for _, index in indexes {
		index.fns.free()
		index.types.free()
		index.methods.free()
	}
	indexes.free()
	mq.queue.free()
	mq.reached_types.free()
	mq.method_names.free()
	return mq.kept
}

// module_reach_refs queues the module decls `refs` (collected in module `mod_alias`, `''` for the program) reach.
fn (c &Cat) module_reach_refs(indexes #[string]ModuleReachIndex, mod_alias string, refs ReachRefs, mq &ModuleReachQueue) {
	al := c.allocator
	new_types := []string{@allocator: al}
	new_names := []string{@allocator: al}
	used_modules := []string{@allocator: al}
	defer {
		new_types.free()
		new_names.free()
		used_modules.free()
	}
	for ident, _ in refs.idents {
		if ident in c.facts.modules {
			used_modules << ident
		}
		for _, m in [2]string{mod_alias, w.c_builtin_ident} {
			if m !in indexes {
				continue
			}
			// NOTE: port: `indexes[m].fns` of a struct map value emits a C `[]` index (cgen)
			index := indexes[m]
			if ident in index.fns {
				c.module_reach_keep(m, index.fns[ident], mq)
			}
		}
		base := reach_base_ident(ident)
		if base !in mq.reached_types {
			mq.reached_types[base] = true
			new_types << base
		}
	}
	for name, _ in refs.methods {
		// `mod.fn(...)`
		for _, m in used_modules {
			if m !in indexes {
				continue
			}
			index := indexes[m]
			if name in index.fns {
				c.module_reach_keep(m, index.fns[name], mq)
			}
		}
		if name !in mq.method_names {
			mq.method_names[name] = true
			new_names << name
		}
	}
	if new_types.len == 0 && new_names.len == 0 {
		return
	}
	for other_alias, index in indexes {
		for _, ident in new_types {
			if ident in index.types {
				c.module_reach_keep(other_alias, index.types[ident], mq)
			}
		}
		for _, m in index.methods {
			if (m.recv in mq.reached_types || w.is_builtin_type_ident(m.recv)) && m.name in mq.method_names
				&& (m.recv in new_types || m.name in new_names) {
				c.module_reach_keep(other_alias, m.sid, mq)
			}
		}
	}
}

// module_reach_keep queues the module decl `sid` of module `mod_alias` if it is not already kept.
fn (c &Cat) module_reach_keep(mod_alias string, sid ast.StmtId, mq &ModuleReachQueue) {
	if mod_alias !in mq.kept {
		m := c.facts.modules[mod_alias]
		n := m.code_ast.stmts.len
		mq.kept[mod_alias] = []bool{len: n, @allocator: c.allocator}
	}
	kept := mq.kept[mod_alias]
	if int(sid) < kept.len && kept[sid] {
		return
	}
	if int(sid) < kept.len {
		kept[sid] = true
	}
	mq.queue << ModuleReachItem{
		mod_alias: mod_alias
		sid:       sid
	}
}

// reach_base_ident returns the type ident `ident` names without module, container and `&` prefixes.
// NOTE: port: a view into `ident`, no copy
fn reach_base_ident(ident string) string {
	start := 0
	for i := 0; i < int(ident.len); i++ {
		ch := ident.at(i)
		if ch == `]` || ch == `.` || ch == `&` {
			start = i + 1
		}
	}
	return string{
		str: &u8(ident.str) + start
		len: ident.len - u32(start)
	}
}
