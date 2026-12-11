// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.facts
$import w.types

$if @d.time_cat || @d.time_all {
	$import time
}

// rewrite_all rewrites all checked declarations and checks declarations used by rewritten code.
fn (c &Cat) rewrite_all() {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			c.trace_time('rewrite', sw.elapsed().nanoseconds())
		}
	}
	c.layout = c.facts.data_layout()
	c.rewrite_pending()
	c.rewrite_script()
	c.check_queued_decls()
	c.rewrite_pending()
	c.prepare_entry()
	c.check_queued_decls()
	c.rewrite_pending()
	if c.comptime_runs.len > 0 {
		c.run_comptime()
		c.check_queued_decls()
		c.rewrite_pending()
	}
}

// rewrite_pending rewrites all checked declarations not rewritten yet.
fn (c &Cat) rewrite_pending() {
	// NOTE: declarations still being checked, if a compile time call runs inside one, are rewritten later
	if c.rewrite_later.len > 0 {
		later :: c.rewrite_later.clone(c.allocator)
		c.rewrite_later.clear()
		for sym in later {
			if sym.key in c.checking_keys {
				c.rewrite_later << sym
			} else {
				c.rewrite_decl_once(sym)
				c.check_queued_decls()
			}
		}
	}
	for c.rewritten_upto < int(c.checked_list.len) {
		sym := c.checked_list[c.rewritten_upto]
		c.rewritten_upto++
		if sym.key in c.checking_keys {
			c.rewrite_later << sym
			continue
		}
		c.rewrite_decl_once(sym)
		c.check_queued_decls()
	}
}

// rewrite_decl rewrites fn body or initializer of `sym`.
fn (c &Cat) rewrite_decl(sym Sym) {
	unit := sym.unit
	a := unit.code_ast
	saved :: c.fn_ctx
	saved_env :: c.poly_env
	c.poly_env = if sym.key in c.instance_envs { c.instance_envs[sym.key] } else { &PolyEnv(nil) }
	defer {
		c.poly_env = saved_env
	}
	if sym.kind == .function {
		unit.rewritten_exprs.set(sym.expr)
		decl_fn :: a.fn_data(a.expr(sym.expr))
		c.fn_ctx = c.make_fn_ctx(unit, decl_fn.value, sym.key, decl_fn.return_tid)
		c.fn_ctx.scope_id = sym.key
		// rewriting the body can add fn data to the AST (like generated `str` methods) they can move `decl_fn`...
		body :: decl_fn.body
		if body != ast.c_nothing {
			c.rewrite_block(body)
			c.rewrite_defers(body)
		}
	} else if sym.kind == .variable && sym.expr != ast.c_nothing {
		c.fn_ctx = c.make_fn_ctx(unit, '', sym.key, 0)
		c.fn_ctx.scope_id = sym.decl_scope_id
		c.fn_ctx.pre_stmts = []ast.StmtId{@allocator: c.fn_ctx.unit.code_ast.allocator}
		c.fn_ctx.post_stmts = []ast.StmtId{@allocator: c.fn_ctx.unit.code_ast.allocator}
		if !unit.is_program && unit != c.builtin {
			// module globals initialize before module code, so a literal is built in the global itself
			c.fn_ctx.target_ident = c.sym_ident(sym)
			c.fn_ctx.target_expr = sym.expr
		}
		c.fn_ctx.is_in_const = sym.unit.code_ast.stmt(sym.stmt).data.decl.hints.has(.const)
		c.rewrite_expr(sym.expr)
		if c.fn_ctx.pre_stmts.len > 0 && (unit.is_program || unit == c.builtin) {
			// the program runs its statements in order, so all statements the initializer needs go first
			unit.global_init_temps[int(sym.stmt)] = c.fn_ctx.pre_stmts
		} else if c.fn_ctx.pre_stmts.len > 0 || c.fn_ctx.post_stmts.len > 0 {
			// statements the initializer needs go before the global, elements of a global built in place after it
			unit.global_init_temps[int(sym.stmt)] = c.fn_ctx.pre_stmts
			unit.global_init_stmts[int(sym.stmt)] = c.fn_ctx.post_stmts
		}
	}
	c.fn_ctx = saved
}

// rewrite_script rewrites top level statements of the program.
fn (c &Cat) rewrite_script() {
	unit := c.program
	a := unit.code_ast
	c.fn_ctx = c.make_fn_ctx(unit, w.c_main_fn_ident, c.program_key, 0)
	c.fn_ctx.scope_id = unit.scope_id
	out := []ast.StmtId{cap: int(a.body.len), @allocator: a.allocator}
	body_len :: int(a.body.len)
	for i := 0; i < body_len; i++ {
		sid := a.body[i]
		kind :: a.stmt_kind(sid)
		if i < c.builtin_stmt_count || kind == .decl || kind == .struct_decl || kind == .enum_decl || kind == .alias_decl {
			out << sid
			continue
		}
		c.rewrite_stmt_into(sid, &out)
	}
	c.rewrite_script_defers(&out)
	// declarations added while rewriting, like generated methods and instances
	for i := body_len; i < int(a.body.len); i++ {
		out << a.body[i]
	}
	a.body = out
}

// rewrite_script_defers rewrites `defer` statements among top level statements of a script, which run if the
// script ends, like defer bodies of a fn.
fn (c &Cat) rewrite_script_defers(out &[]ast.StmtId) {
	a := c.program.code_ast
	stmts := []ast.StmtId{@allocator: a.allocator}
	first := -1
	// a top level `defer` applies to the statements after it
	for i, sid in out {
		if i < c.builtin_stmt_count || c.is_script_decl(a, sid) {
			continue
		}
		if first < 0 && a.stmt_kind(sid) != .defer_stmt {
			continue
		}
		if first < 0 {
			first = i
		}
		stmts << sid
	}
	if stmts.len == 0 {
		return
	}
	body := c.make_block(stmts, c.program.scope_id, false, a.stmt(stmts[0]).pos)
	if !c.has_defer_stmt(a, body) {
		return
	}
	c.rewrite_defers(body)
	kept := []ast.StmtId{cap: out.len, @allocator: a.allocator}
	for i, sid in out {
		if i == first {
			kept << body
		}
		if i < c.builtin_stmt_count || i < first || c.is_script_decl(a, sid) {
			kept << sid
		}
	}
	out.clear()
	for sid in kept {
		out << sid
	}
}

// is_script_decl returns `true` if `sid` is a fn or type declaration of a script.
fn (c &Cat) is_script_decl(a &ast.Ast, sid ast.StmtId) bool {
	st :: a.stmt(sid)
	match st.kind {
		.struct_decl, .enum_decl, .alias_decl {
			return true
		}
		.decl {
			value := st.data.decl.value
			return value != ast.c_nothing && a.expr_kind(value) == .fn_expr
		}
		else {
			return false
		}
	}
}

// rewrite_block rewrites statements of block `sid` in place.
fn (c &Cat) rewrite_block(sid ast.StmtId) {
	a := c.fn_ctx.unit.code_ast
	st :: a.stmt(sid)
	if st.kind != .block {
		saved :: c.fn_ctx.pre_stmts
		c.fn_ctx.pre_stmts = []ast.StmtId{@allocator: c.fn_ctx.unit.code_ast.allocator}
		c.rewrite_stmt(sid)
		if c.fn_ctx.pre_stmts.len > 0 {
			body := []ast.StmtId{cap: int(c.fn_ctx.pre_stmts.len) + 1, @allocator: a.allocator}
			for pre_sid in c.fn_ctx.pre_stmts {
				body << pre_sid
			}
			body << c.make_stmt(a.stmt(sid))
			a.set_stmt(sid, ast.Stmt{
				kind: .block
				pos:  st.pos
				data: ast.StmtData{block: ast.BlockData{body: body, scope_id: c.cur_scope()}}
			})
		}
		c.fn_ctx.pre_stmts = saved
		return
	}
	saved_scope :: c.fn_ctx.scope_id
	c.fn_ctx.scope_id = st.data.block.scope_id
	out := []ast.StmtId{cap: int(st.data.block.body.len) + 4, @allocator: a.allocator}
	for child_sid in st.data.block.body {
		c.rewrite_stmt_into(child_sid, &out)
	}
	a.stmt_ref(sid).data.block.body = out
	c.fn_ctx.scope_id = saved_scope
}

// rewrite_stmt_into rewrites `sid` and appends it to `out`, after the statements it needs.
fn (c &Cat) rewrite_stmt_into(sid ast.StmtId, out &[]ast.StmtId) {
	saved :: c.fn_ctx.pre_stmts
	c.fn_ctx.pre_stmts = []ast.StmtId{@allocator: c.fn_ctx.unit.code_ast.allocator}
	c.rewrite_stmt(sid)
	for pre_sid in c.fn_ctx.pre_stmts {
		out << pre_sid
	}
	kind :: c.fn_ctx.unit.code_ast.stmt_kind(sid)
	if kind != .semicolon {
		out << sid
	}
	c.fn_ctx.pre_stmts = saved
}

// rewrite_stmt rewrites statement `sid` in place.
fn (c &Cat) rewrite_stmt(sid ast.StmtId) {
	unit :: c.fn_ctx.unit
	a := unit.code_ast
	st := a.stmt(sid)
	match st.kind {
		.block {
			if st.data.block.is_scoped {
				c.rewrite_block(sid)
			} else {
				out := []ast.StmtId{cap: int(st.data.block.body.len), @allocator: a.allocator}
				for child_sid in st.data.block.body {
					c.rewrite_stmt_into(child_sid, &out)
				}
				a.stmt_ref(sid).data.block.body = out
			}
		}
		.expr_stmt {
			c.rewrite_discarded_expr(st.data.es.expr)
		}
		.decl {
			if st.data.decl.value != ast.c_nothing {
				saved_const :: c.fn_ctx.is_in_const
				c.fn_ctx.is_in_const = st.data.decl.hints.has(.const)
				c.rewrite_expr(st.data.decl.value)
				c.fn_ctx.is_in_const = saved_const
			}
		}
		.return_stmt {
			if st.data.es.expr != ast.c_nothing {
				c.rewrite_expr(st.data.es.expr)
			}
		}
		.for_stmt {
			c.rewrite_for(sid, st)
		}
		.assert_stmt {
			c.rewrite_assert(sid, st)
		}
		.print_stmt {
			c.rewrite_expr(st.data.print.expr)
		}
		.defer_stmt {
			c.rewrite_block(st.data.defer.stmt_body)
		}
		.context_push {
			c.rewrite_block(st.data.defer.stmt_body)
		}
		.break_stmt, .continue_stmt, .semicolon {}
		.struct_decl, .enum_decl, .alias_decl, .c_block, .import_stmt, .mark {}
		else {
			panic('(${@code.file}:${@code.line}) unexpected statement `${st.kind}`')
		}
	}
}

// rewrite_discarded_expr rewrites expression `id` of an expression statement or a `for` increment, whose
// value is not used. Pushes and map stores become calls.
fn (c &Cat) rewrite_discarded_expr(id ast.ExprId) {
	a := c.fn_ctx.unit.code_ast
	e := a.expr(id)
	if e.kind == .infix && e.data.infix.operator.kind == .left_shift {
		left_type := c.type_of(e.data.infix.left)
		if c.ts.kind_of(c.type_of_unaliased(c.ts.with_refs(left_type, 0))) == .array {
			c.rewrite_push(id, e)
			return
		}
	}
	if e.kind == .assign {
		left := a.expr(e.data.infix.left)
		if left.kind == .index {
			base_type := c.type_of_unaliased(c.ts.with_refs(c.type_of(left.data.index.left), 0))
			if c.ts.kind_of(base_type) == .map_type {
				c.rewrite_map_set(id, left, e.data.infix.right)
				return
			}
		}
		c.rewrite_lvalue(e.data.infix.left)
	}
	c.rewrite_expr(id)
}

// rewrite_infix_chain rewrites nested infix operator `id`.
fn (c &Cat) rewrite_infix_chain(id ast.ExprId) {
	unit := c.fn_ctx.unit
	a := unit.code_ast
	chain := []ast.ExprId{@allocator: c.allocator}
	chain << id
	node := a.expr(id).data.infix.left
	for a.expr_kind(node) == .infix && !unit.rewritten_exprs.get(node) {
		kind :: a.expr(node).data.infix.operator.kind
		if kind == .key_in || kind == .not_in {
			break
		}
		unit.rewritten_exprs.set(node)
		chain << node
		node = a.expr(node).data.infix.left
	}
	c.rewrite_expr(node)
	// NOTE: use loop to avoid stack overflows on long chains
	for i := chain.len - 1; i >= 0; i-- {
		e := a.expr(chain[i])
		kind :: e.data.infix.operator.kind
		if kind == .and || kind == .or {
			c.rewrite_lazy_right(chain[i], e)
		} else {
			c.rewrite_expr(e.data.infix.right)
		}
	}
	chain.free()
}

// rewrite_expr rewrites expression `id` in place.
fn (c &Cat) rewrite_expr(id ast.ExprId) {
	if id == ast.c_nothing {
		return
	}
	unit := c.fn_ctx.unit
	a := unit.code_ast
	if unit.rewritten_exprs.get(id) {
		return
	}
	unit.rewritten_exprs.set(id)
	kind :: a.expr_kind(id)
	if kind == .ident || kind == .basic_lit || kind == .nil_lit {
		// most common nodes, nothing to rewrite
		return
	}
	e := a.expr(id)
	match e.kind {
		.string_inter {
			c.rewrite_string_inter(id, e)
		}
		.struct_init {
			c.rewrite_struct_init(id, e)
		}
		.enum_value {
			c.rewrite_enum_value(id, e)
		}
		.array_init {
			c.rewrite_array_init(id, e)
		}
		.map_init {
			c.rewrite_map_init(id, e)
		}
		.index {
			c.rewrite_index(id, e)
		}
		.infix {
			op_kind :: e.data.infix.operator.kind
			if op_kind == .key_in || op_kind == .not_in {
				c.rewrite_in(id, e)
				return
			}
			c.rewrite_infix_chain(id)
		}
		.prefix {
			if e.data.prefix.operator.kind == .amp && c.is_heap_init_literal(e.data.prefix.right) {
				c.rewrite_heap_init(id, e)
				return
			}
			c.rewrite_expr(e.data.prefix.right)
			if e.data.prefix.operator.kind == .amp {
				c.rewrite_addr_of(id)
				addr_expr := a.expr(id)
				if addr_expr.kind == .prefix && addr_expr.data.prefix.operator.kind == .amp {
					c.note_addr_taken(addr_expr.data.prefix.right)
				}
			}
		}
		.assign {
			c.rewrite_expr(e.data.infix.left)
			c.rewrite_expr(e.data.infix.right)
		}
		.group {
			c.rewrite_expr(e.data.group.left)
		}
		.cast_expr {
			c.rewrite_expr(e.data.group.left)
			c.rewrite_enum_cast(id, e)
		}
		.member {
			c.rewrite_expr(e.data.ident.left)
		}
		.call {
			c.rewrite_call(id, e)
		}
		.fn_expr {
			fn_lit := a.fn_data(e)
			if fn_lit.body != ast.c_nothing {
				saved :: c.fn_ctx
				c.fn_ctx = c.make_fn_ctx(unit, fn_lit.value, saved.key, fn_lit.return_tid)
				c.fn_ctx.scope_id = ast.fn_scope_id(c.ts, fn_lit)
				c.rewrite_block(fn_lit.body)
				c.rewrite_defers(fn_lit.body)
				c.fn_ctx = saved
			}
		}
		.if_expr {
			c.rewrite_if(id, e)
		}
		.comptime_expr {
			c.rewrite_comptime_expr(id, e)
		}
		.context_expr, .comptime_const, .mark {}
		else {
			panic('(${@code.file}:${@code.line}) unexpected expression `${e.kind}`')
		}
	}
}

// rewrite_if rewrites conditions and branches of `if` expression `id`.
// NOTE: temporaries of `else if` conditions go to the preludes of their branches.
fn (c &Cat) rewrite_if(id ast.ExprId, e ast.Expr) {
	a := c.fn_ctx.unit.code_ast
	if_data := e.data.if
	if if_data.unwrap_ident != '' && a.expr_kind(if_data.cond) == .index {
		c.rewrite_if_map_unwrap(id, e)
		return
	}
	c.rewrite_expr(if_data.cond)
	c.rewrite_block(if_data.body)
	c.rewrite_if_else_branches(id, if_data)
}

// rewrite_if_else_branches rewrites `else if` and `else` branches of `if` expression `id`.
fn (c &Cat) rewrite_if_else_branches(id ast.ExprId, if_data ast.IfExprData) {
	a := c.fn_ctx.unit.code_ast
	for i, branch in if_data.elseif {
		saved :: c.fn_ctx.pre_stmts
		c.fn_ctx.pre_stmts = []ast.StmtId{@allocator: c.fn_ctx.unit.code_ast.allocator}
		for pre_sid in branch.prelude {
			c.rewrite_stmt(pre_sid)
		}
		c.rewrite_expr(branch.cond)
		if c.fn_ctx.pre_stmts.len > 0 {
			prelude := []ast.StmtId{cap: int(branch.prelude.len + c.fn_ctx.pre_stmts.len), @allocator: a.allocator}
			for pre_sid in branch.prelude {
				prelude << pre_sid
			}
			for pre_sid in c.fn_ctx.pre_stmts {
				prelude << pre_sid
			}
			a.expr_ref(id).data.if.elseif[i].prelude = prelude
		}
		c.fn_ctx.pre_stmts = saved
		c.rewrite_block(branch.body)
	}
	if if_data.else_id != ast.c_nothing {
		c.rewrite_block(if_data.else_id)
	}
}

// rewrite_call rewrites callee and arguments of call `id` and packs variadic arguments into a fixed array.
fn (c &Cat) rewrite_call(id ast.ExprId, e ast.Expr) {
	unit := c.fn_ctx.unit
	a := unit.code_ast
	call_data :: e.data.call
	c.rewrite_expr(call_data.left)
	callee_type := c.type_of(call_data.left)
	if fnt := c.type_fn_data(callee_type) {
		c.pack_variadic(id, fnt)
	}
	args := a.expr(id).data.call.exprs
	for i, arg in args {
		c.rewrite_expr(arg)
		if unit.print_args.get(arg) {
			args[i] = c.make_str_call(arg, c.type_of(arg), a.expr(arg).pos)
		}
	}
	if call_data.or_block != ast.c_nothing {
		c.rewrite_block(call_data.or_block)
	}
	if unit.container_calls.get(id) {
		c.rewrite_container_call(id)
	}
}

// rewrite_container_call passes element arguments of a builtin `array` or `map` method as `&tmp` and
// dereferences an element result.
fn (c &Cat) rewrite_container_call(id ast.ExprId) {
	a := c.fn_ctx.unit.code_ast
	e :: a.expr(id)
	callee :: a.expr(e.data.call.left)
	method :: c.find_method(c.type_of(callee.data.ident.left), callee.data.ident.value) or { return }
	fnt :: c.ts.get(method.tid).data.fnt
	args := e.data.call.exprs
	for i, param in fnt.params {
		if i > 0 && i < int(args.len) && c.ts.is_voidptr(param.tid) {
			arg := args[i]
			arg_type := c.type_of(arg)
			args[i] = c.addr_of_tmp(arg, arg_type, 'arr_val_', e.pos)
		}
	}
	// `make_member` can grow `a.exprs`, so `expr_ref` comes after it
	member :: c.make_member(callee.data.ident.left, callee.data.ident.value, callee.data.ident.scope_id, method.tid, callee.pos)
	a.expr_ref(id).data.call.left = member
	c.set_member_access(a.expr(id).data.call.left, facts.Access{
		kind:            .method
		method_scope_id: method.key
		type_scope_id:   facts.parent_scope_id(method.key)
		target_scope_id: method.key
	})
	return_type := fnt.return_type
	call_type := c.type_of(id)
	if return_type > 0 && c.ts.is_voidptr(return_type) && !c.ts.is_voidptr(call_type) && call_type > 0 {
		call := c.make_expr(a.expr(id), return_type)
		a.set_expr(id, a.expr(c.make_prefix(.star, '*', c.make_cast(call, c.ts.with_refs(call_type, c.type_ref_count(call_type) + 1), e.pos), call_type, e.pos)))
	}
}

// pack_variadic replaces arguments of a variadic parameter with one fixed array literal.
fn (c &Cat) pack_variadic(id ast.ExprId, fnt types.FnData) {
	a := c.fn_ctx.unit.code_ast
	variadic_index := -1
	for i, param in fnt.params {
		if param.is_variadic {
			variadic_index = i
		}
	}
	if variadic_index < 0 {
		return
	}
	e :: a.expr(id)
	args :: e.data.call.exprs
	after := int(fnt.params.len) - 1 - variadic_index
	variadic_count := int(args.len) - variadic_index - after
	if variadic_count == 1 {
		// an array is passed as is
		arg_type := c.type_of(args[variadic_index])
		arg_kind :: c.type_kind(arg_type)
		if (arg_kind == .array || arg_kind == .fixed_array)
			&& c.is_same_type(c.type_of_elem(arg_type), c.type_of_elem(fnt.params[variadic_index].tid)) {
			return
		}
	}
	elem_type := c.type_of_elem(fnt.params[variadic_index].tid)
	elems := []ast.ExprId{cap: variadic_count, @allocator: a.allocator}
	for i := variadic_index; i < variadic_index + variadic_count; i++ {
		elems << args[i]
	}
	fixed_type := c.ts.add_fixed_array(elem_type, variadic_count, 0)
	pack :: c.make_expr(ast.Expr{
		kind: .array_init
		pos:  e.pos
		data: ast.ExprData{array_ini: ast.ArrayInitData{tid: fixed_type, exprs: elems, is_fixed: true}}
	}, fixed_type)
	new_args := []ast.ExprId{cap: variadic_index + 1 + after, @allocator: a.allocator}
	for i := 0; i < variadic_index; i++ {
		new_args << args[i]
	}
	new_args << pack
	for i := variadic_index + variadic_count; i < int(args.len); i++ {
		new_args << args[i]
	}
	a.expr_ref(id).data.call.exprs = new_args
}

// rewrite_comptime_expr replaces `$sizeof` with an integer literal.
fn (c &Cat) rewrite_comptime_expr(id ast.ExprId, e ast.Expr) {
	a := c.fn_ctx.unit.code_ast
	comptime_data :: e.data.ct
	match comptime_data.ct_ident {
		.sizeof {
			tid := if comptime_data.poly_args.len > 0 { c.type_resolve(comptime_data.poly_args[0], c.cur_scope(), e.pos) } else { c.type_of(comptime_data.left) }
			if c.build_env.backend == .vm {
				a.set_expr(id, a.expr(c.make_sizeof_expr(tid, e.pos)))
				return
			}
			size := c.type_size(tid)
			a.set_expr(id, a.expr(c.make_int(size, .int, e.pos)))
		}
		.offsetof, .run, .system_library, .library {}
		else {
			panic('(${@code.file}:${@code.line}) unexpected compile time expression `${comptime_data.ct_ident}`')
		}
	}
}

// type_size returns C ABI size of `tid`.
@[inline]
fn (c &Cat) type_size(tid types.TypeId) int {
	return c.type_layout_size(tid)
}

// type_size_expr returns size of `tid` as an integer literal, except on VM and `@[foreign]` C type.
fn (c &Cat) type_size_expr(tid types.TypeId, pos w.Pos) ast.ExprId {
	if (c.build_env.backend == .c && c.is_foreign_unsized(tid)) || c.build_env.backend == .vm {
		return c.make_sizeof_expr(tid, pos)
	}
	return c.make_int(c.type_size(tid), .int, pos)
}

// make_offsetof_expr returns `$offsetof` of field `field_index` of `struct_tid`.
fn (c &Cat) make_offsetof_expr(struct_tid types.TypeId, field_index int, pos w.Pos) ast.ExprId {
	args := []types.TypeId{cap: 1, @allocator: c.ts.allocator}
	args << struct_tid
	return c.make_expr(ast.Expr{
		kind: .comptime_expr
		pos:  pos
		data: ast.ExprData{
			ct: ast.ComptimeExprData{ct_ident: .offsetof, left: c.make_int(field_index, .int, pos), poly_args: args}
		}
	}, c.ts.add_primitive(.int))
}

fn (c &Cat) replace_layout_expr(id ast.ExprId) {
	a := c.fn_ctx.unit.code_ast
	e := a.expr(id)
	if e.kind != .comptime_expr || e.data.ct.poly_args.len == 0 {
		return
	}
	value := match e.data.ct.ct_ident {
		.sizeof { c.type_size(e.data.ct.poly_args[0]) }
		.offsetof { c.type_field_offset(e.data.ct.poly_args[0], a.expr(e.data.ct.left).data.lit.value.int()) }
		else { return }
	}
	a.set_expr(id, a.expr(c.make_int(value, .int, e.pos)))
}

fn (c &Cat) make_sizeof_expr(tid types.TypeId, pos w.Pos) ast.ExprId {
	args := []types.TypeId{cap: 1, @allocator: c.ts.allocator}
	args << tid
	return c.make_expr(ast.Expr{
		kind: .comptime_expr
		pos:  pos
		data: ast.ExprData{ct: ast.ComptimeExprData{ct_ident: .sizeof, poly_args: args}}
	}, c.ts.add_primitive(.int))
}

// make_tmp_decl declares a temporary initialized with `value` before the current statement and returns its ident.
fn (c &Cat) make_tmp_decl(prefix string, value ast.ExprId, tid types.TypeId, pos w.Pos) ast.ExprId {
	name := c.tmp_name(prefix)
	scope := c.cur_scope()
	c.fn_ctx.pre_stmts << c.make_decl(name, value, tid, scope, pos)
	return c.make_ident(name, scope, tid, pos)
}

// addr_of returns `&expr_id`, with `expr_id` first stored in a temporary if it is not an identifier.
fn (c &Cat) addr_of(expr_id ast.ExprId, prefix string) ast.ExprId {
	a := c.fn_ctx.unit.code_ast
	tid := c.type_of(expr_id)
	pos := a.expr(expr_id).pos
	kind :: a.expr_kind(expr_id)
	target := expr_id
	if kind != .ident {
		target = c.make_tmp_decl(prefix, expr_id, tid, pos)
	} else {
		target = c.make_ident(a.expr(expr_id).data.ident.value, a.expr(expr_id).data.ident.scope_id, tid, pos)
	}
	return c.make_prefix(.amp, '&', target, c.ts.with_refs(tid, c.type_ref_count(tid) + 1), pos)
}

// builtin_fn_ident returns an ident of prelude fn `name` and marks the fn used.
fn (c &Cat) builtin_fn_ident(name string, pos w.Pos) ast.ExprId {
	sym := c.builtin.syms[name] or {
		c.error('internal error: the builtin prelude has no `${name}`'@error, pos)
		return c.make_ident(name, w.c_global_ident, 0, pos)
	}
	c.use_decl(sym)
	return c.make_ident(name, w.c_global_ident, sym.tid, pos)
}

// make_builtin_call returns a call of prelude fn `name` with `args`.
fn (c &Cat) make_builtin_call(name string, args []ast.ExprId, pos w.Pos) ast.ExprId {
	callee := c.builtin_fn_ident(name, pos)
	return_type := types.TypeId(0)
	if fnt := c.type_fn_data(c.type_of(callee)) {
		return_type = fnt.return_type
	}
	return c.make_call(callee, args, return_type, pos)
}

// make_module_fn_call returns call `<key>.name(args)` of a fn of loaded module `key`.
fn (c &Cat) make_module_fn_call(key string, name string, args []ast.ExprId, pos w.Pos) ast.ExprId {
	if key !in c.unit_index_by_key || name !in c.units[c.unit_index_by_key[key]].syms {
		c.error('internal error: no fn `${key}.${name}`'@error, pos)
		return c.make_int(0, .int, pos)
	}
	sym := c.units[c.unit_index_by_key[key]].syms[name]
	c.use_decl(sym)
	callee := c.make_member(c.make_ident(key, c.cur_scope(), 0, pos), name, c.cur_scope(), sym.tid, pos)
	return_type := types.TypeId(0)
	if fnt := c.type_fn_data(sym.tid) {
		return_type = fnt.return_type
	}
	return c.make_call(callee, args, return_type, pos)
}

// make_args returns an argument list of `exprs`.
fn (c &Cat) make_args(exprs ...ast.ExprId) []ast.ExprId {
	out := []ast.ExprId{cap: int(exprs.len), @allocator: c.fn_ctx.unit.code_ast.allocator}
	for expr_id in exprs {
		out << expr_id
	}
	return out
}

// rewrite_push rewrites `arr << x` into `arr.__push(&x)`.
fn (c &Cat) rewrite_push(id ast.ExprId, e ast.Expr) {
	a :: c.fn_ctx.unit.code_ast
	infix :: e.data.infix
	c.rewrite_lvalue(infix.left)
	c.rewrite_expr(infix.right)
	arr_type := c.type_of(infix.left)
	elem_type := c.type_of_elem(c.type_of_unaliased(c.ts.with_refs(arr_type, 0)))
	val := c.cast_if_needed(infix.right, elem_type)
	value_ref :: c.addr_of_tmp(val, elem_type, 'arr_push_', e.pos)
	c.call_method_in_place(id, infix.left, arr_type, '__push', [1]ast.ExprId{value_ref}, e.pos)
}

// addr_of_tmp stores `value` of type `tid` in a temporary and returns `&tmp`.
fn (c &Cat) addr_of_tmp(value ast.ExprId, tid types.TypeId, prefix string, pos w.Pos) ast.ExprId {
	tmp := c.make_tmp_decl(prefix, value, tid, pos)
	return c.make_prefix(.amp, '&', tmp, c.type_of_ref(tid), pos)
}

// call_method_in_place replaces `id` with call `recv.name(args)` of a method of `recv_type`.
fn (c &Cat) call_method_in_place(id ast.ExprId, recv ast.ExprId, recv_type types.TypeId, name string, args [1]ast.ExprId, pos w.Pos) {
	a := c.fn_ctx.unit.code_ast
	method := c.find_method(recv_type, name) or {
		c.error('internal error: no method `${name}` for `${c.type_source_name(recv_type)}`'@error, pos)
		return
	}
	c.use_decl(method)
	fnt :: c.ts.get(method.tid).data.fnt
	callee := c.make_member(recv, name, c.cur_scope(), method.tid, pos)
	c.set_member_access(callee, facts.Access{
		kind:            .method
		method_scope_id: method.key
		type_scope_id:   facts.parent_scope_id(method.key)
		target_scope_id: method.key
	})
	recv_arg := c.adapt_refs(recv, recv_type, c.type_ref_count(fnt.params[0].tid))
	a.set_expr(id, ast.Expr{
		kind: .call
		pos:  pos
		data: ast.ExprData{
			call: ast.CallData{
				left:                 callee
				exprs:                if args[0] == ast.c_nothing { c.make_args(recv_arg) } else { c.make_args(recv_arg, args[0]) }
				scope_id:             c.cur_scope()
				is_receiver_injected: true
			}
		}
	})
	c.set_type(id, fnt.return_type)
}

// rewrite_map_set rewrites `m[k] = v` into `__map_set(&m, &k, &v)`.
fn (c &Cat) rewrite_map_set(id ast.ExprId, index ast.Expr, right ast.ExprId) {
	a := c.fn_ctx.unit.code_ast
	c.rewrite_lvalue(index.data.index.left)
	c.rewrite_expr(index.data.index.right)
	c.rewrite_expr(right)
	map_type := c.type_of_unaliased(c.ts.with_refs(c.type_of(index.data.index.left), 0))
	map_data :: c.ts.get(map_type).data.mp
	pos := a.expr(id).pos
	key_ref := c.addr_of_tmp(c.cast_if_needed(index.data.index.right, map_data.key_type), map_data.key_type, 'mset_k_', pos)
	value_ref := c.addr_of_tmp(c.cast_if_needed(right, map_data.value_type), map_data.value_type, 'mset_v_', pos)
	map_arg := c.map_ref(index.data.index.left)
	a.set_expr(id, a.expr(c.make_builtin_call('__map_set', c.make_args(map_arg, key_ref, value_ref), pos)))
	c.set_type(id, 0)
}

// cast_if_needed returns `expr_id` cast to `tid` if it is untyped or of another primitive type.
fn (c &Cat) cast_if_needed(expr_id ast.ExprId, tid types.TypeId) ast.ExprId {
	expr_type := c.type_of(expr_id)
	if c.is_same_type(expr_type, tid) || c.type_prim(tid) == .unknown {
		return expr_id
	}
	return c.make_cast(expr_id, tid, c.fn_ctx.unit.code_ast.expr(expr_id).pos)
}

// map_ref returns `&m` for map expression `map_id`, or `map_id` itself if it is a reference.
fn (c &Cat) map_ref(map_id ast.ExprId) ast.ExprId {
	tid := c.type_of(map_id)
	if c.type_ref_count(tid) > 0 {
		return map_id
	}
	a := c.fn_ctx.unit.code_ast
	map_expr := a.expr(map_id)
	if map_expr.kind == .prefix && map_expr.data.prefix.operator.kind == .star {
		return map_expr.data.prefix.right
	}
	if map_expr.kind != .ident && map_expr.kind != .member && map_expr.kind != .index {
		tmp := c.make_tmp_decl('map_', map_id, tid, map_expr.pos)
		return c.make_prefix(.amp, '&', tmp, c.type_of_ref(tid), map_expr.pos)
	}
	return c.make_prefix(.amp, '&', map_id, c.type_of_ref(tid), a.expr(map_id).pos)
}

// rewrite_index rewrites map reads `m[k]` and checks fixed array indexes.
fn (c &Cat) rewrite_index(id ast.ExprId, e ast.Expr) {
	a := c.fn_ctx.unit.code_ast
	index := e.data.index
	c.rewrite_expr(index.left)
	c.rewrite_expr(index.right)
	left_type := c.type_of(index.left)
	base_type := c.type_of_unaliased(left_type)
	if c.type_ref_count(base_type) == 1 {
		base_type = c.ts.with_refs(base_type, 0)
	}
	kind := c.ts.kind_of(base_type)
	if kind == .map_type && c.type_ref_count(base_type) == 0 {
		map_data :: c.ts.get(base_type).data.mp
		pos := e.pos
		key_ref := c.addr_of_tmp(c.cast_if_needed(index.right, map_data.key_type), map_data.key_type, 'mget_k_', pos)
		zero := c.type_zero_value(map_data.value_type, pos)
		zero_ref := c.addr_of_tmp(zero, map_data.value_type, 'mget_z_', pos)
		value_ref_type := c.type_of_ref(map_data.value_type)
		voidptr_type := c.ts.with_refs(c.ts.tid_void(), 1)
		if index.or_block != ast.c_nothing {
			check := c.make_builtin_call('__map_get_check', c.make_args(c.map_ref(index.left), key_ref), pos)
			value_ptr := c.make_tmp_decl('mget_r_', check, voidptr_type, pos)
			c.rewrite_index_or(id, index.or_block, c.make_infix(.eq, '==', value_ptr, c.make_expr(ast.Expr{kind: .nil_lit, pos: pos}, c.ts.tid_nil()), c.ts.add_primitive(.bool), pos), value_ptr, map_data.value_type, pos)
			return
		}
		get := c.make_builtin_call('__map_get', c.make_args(c.map_ref(index.left), key_ref, zero_ref), pos)
		value_ptr := c.make_tmp_decl('mget_r_', get, voidptr_type, pos)
		val := c.make_prefix(.star, '*', c.make_cast(value_ptr, value_ref_type, pos), map_data.value_type, pos)
		a.set_expr(id, a.expr(val))
		return
	}
	if kind == .fixed_array && index.or_block == ast.c_nothing && !c.build_env.has_define(w.c_no_bounds_checking_define) {
		index_expr :: a.expr(index.right)
		if index_expr.kind != .basic_lit {
			fixed_len := c.ts.get(base_type).data.fa.len
			i64_type := c.ts.add_primitive(.i64)
			checked_index :: c.make_builtin_call(w.c_builtin_fixed_index_fn, c.make_args(c.make_cast(index.right, i64_type, e.pos), c.make_int(fixed_len, .i64, e.pos)), e.pos)
			a.expr_ref(id).data.index.right = checked_index
		}
	}
	if index.or_block != ast.c_nothing
		&& (kind == .array || kind == .fixed_array || kind == .string_type || c.ts.is_builtin_string(base_type))
		&& c.is_pure(index.left) && c.is_pure(index.right) {
		if fallback := c.simple_or_value(index.or_block) {
			// `a[i] or { v }` is `if i >= 0 && i < a.len { a[i] } else { v }`
			c.rewrite_index_or_ternary(id, e, kind, fallback)
			return
		}
	}
	if index.or_block != ast.c_nothing
		&& (kind == .array || kind == .fixed_array || kind == .string_type || c.ts.is_builtin_string(base_type)) {
		if kind != .fixed_array && !c.is_pure(index.left) {
			// `len` and the element both read the left operand
			left_tmp :: c.make_tmp_decl('idx_left_', index.left, left_type, e.pos)
			a.expr_ref(id).data.index.left = left_tmp
		}
		index_tmp := c.make_tmp_decl('idx_', c.cast_if_needed(index.right, c.ts.add_primitive(.int)), c.ts.add_primitive(.int), e.pos)
		len_expr := c.make_member(a.expr(id).data.index.left, w.c_array_len_field, c.cur_scope(), c.ts.add_primitive(.int), e.pos)
		if kind == .fixed_array {
			len_expr = c.make_int(c.ts.get(base_type).data.fa.len, .int, e.pos)
		} else if kind != .array {
			len_expr = c.make_cast(len_expr, c.ts.add_primitive(.int), e.pos)
		}
		bool_type := c.ts.add_primitive(.bool)
		out_of_range := c.make_infix(.or, '||', c.make_infix(.lt, '<', index_tmp, c.make_int(0, .int, e.pos), bool_type, e.pos), c.make_infix(.ge, '>=', index_tmp, len_expr, bool_type, e.pos), bool_type, e.pos)
		a.expr_ref(id).data.index.right = index_tmp
		a.expr_ref(id).data.index.or_block = ast.c_nothing
		elem_type := c.type_of(id)
		val := c.make_expr(a.expr(id), elem_type)
		c.rewrite_index_or_value(id, index.or_block, out_of_range, val, elem_type, e.pos)
	}
}

// rewrite_index_or rewrites `m[k] or { ... }`, where `missing` checks for a missing key and `value_ptr` points
// at the value.
fn (c &Cat) rewrite_index_or(id ast.ExprId, or_block ast.StmtId, missing ast.ExprId, value_ptr ast.ExprId, value_type types.TypeId, pos w.Pos) {
	a :: c.fn_ctx.unit.code_ast
	val := c.make_prefix(.star, '*', c.make_cast(value_ptr, c.type_of_ref(value_type), pos), value_type, pos)
	c.rewrite_index_or_value(id, or_block, missing, val, value_type, pos)
}

// rewrite_index_or_value replaces `id` with a temporary containing `val`, or the `or` block value if `missing`.
fn (c &Cat) rewrite_index_or_value(id ast.ExprId, or_block ast.StmtId, missing ast.ExprId, val ast.ExprId, value_type types.TypeId, pos w.Pos) {
	a := c.fn_ctx.unit.code_ast
	result_ident := c.tmp_name('or_')
	scope := c.cur_scope()
	c.fn_ctx.pre_stmts << c.make_decl(result_ident, c.type_zero_value(value_type, pos), value_type, scope, pos)
	// last expression of the `or` block is the value
	c.rewrite_block(or_block)
	or_stmt := a.stmt(or_block)
	body := or_stmt.data.block.body.clone(a.allocator)
	if body.len > 0 {
		last := body[int(body.len) - 1]
		if a.stmt_kind(last) == .expr_stmt {
			last_expr := a.stmt(last).data.es.expr
			if !c.is_void(c.type_of(last_expr)) {
				body[int(body.len) - 1] = c.make_assign_stmt(c.make_ident(result_ident, scope, value_type, pos), last_expr, pos)
			}
		}
	}
	a.stmt_ref(or_block).data.block.body = body
	found_block := c.make_block(c.make_stmts(c.make_assign_stmt(c.make_ident(result_ident, scope, value_type, pos), val, pos)), scope, true, pos)
	c.fn_ctx.pre_stmts << c.make_if_stmt(missing, or_block, found_block, pos)
	a.set_expr(id, a.expr(c.make_ident(result_ident, scope, value_type, pos)))
	c.set_type(id, value_type)
}

// make_stmts returns a statement list of `sids`.
fn (c &Cat) make_stmts(sids ...ast.StmtId) []ast.StmtId {
	out := []ast.StmtId{cap: int(sids.len), @allocator: c.fn_ctx.unit.code_ast.allocator}
	for sid in sids {
		out << sid
	}
	return out
}

// rewrite_in rewrites `x in m`, `x in arr` and `!in` into builtin helper calls.
fn (c &Cat) rewrite_in(id ast.ExprId, e ast.Expr) {
	a := c.fn_ctx.unit.code_ast
	infix :: e.data.infix
	c.rewrite_expr(infix.left)
	pos := e.pos
	right :: a.expr(infix.right)
	right_type := c.type_of_unaliased(c.ts.with_refs(c.type_of(infix.right), 0))
	bool_type := c.ts.add_primitive(.bool)
	result := ast.c_nothing
	if right.kind == .array_init {
		// `x in [a, b]` becomes a chain of `==`
		left_type := c.type_of(infix.left)
		needle := infix.left
		if a.expr_kind(needle) != .ident {
			needle = c.make_tmp_decl('in_', needle, left_type, pos)
		}
		for elem_id in right.data.array_ini.exprs {
			c.rewrite_expr(elem_id)
			is_equal := c.make_infix(.eq, '==', c.make_ident(a.expr(needle).data.ident.value, a.expr(needle).data.ident.scope_id, left_type, pos), elem_id, bool_type, pos)
			result = if result == ast.c_nothing { is_equal } else { c.make_infix(.or, '||', result, is_equal, bool_type, pos) }
		}
		if result == ast.c_nothing {
			result = c.make_bool(false, pos)
		}
		a.set_nil(infix.right) // elements are compared one by one
	} else {
		c.rewrite_expr(infix.right)
		if c.ts.kind_of(right_type) == .map_type {
			key_type := c.ts.get(right_type).data.mp.key_type
			key_ref := c.addr_of_tmp(c.cast_if_needed(infix.left, key_type), key_type, 'in_k_', pos)
			result = c.make_builtin_call('__map_exists', c.make_args(c.map_ref(infix.right), key_ref), pos)
		} else {
			elem_type := c.type_of_elem(right_type)
			value_ref := c.addr_of_tmp(c.cast_if_needed(infix.left, elem_type), elem_type, 'in_v_', pos)
			arr := infix.right
			if c.ts.kind_of(right_type) == .fixed_array {
				arr = c.array_view(infix.right, right_type, pos)
			}
			// `elem_kind` `1` compares strings by text, `0` compares bytes
			elem_kind := if c.is_string(elem_type) { 1 } else { 0 }
			result = c.make_builtin_call('__array_exists', c.make_args(c.map_ref(arr), value_ref, c.make_int(elem_kind, .int, pos)), pos)
		}
	}
	if infix.operator.kind == .not_in {
		result = c.make_prefix(.not, '!', result, bool_type, pos)
	}
	a.set_expr(id, a.expr(result))
	c.set_type(id, bool_type)
}

// rewrite_lazy_right rewrites right operand of `a && b` and `a || b`.
// NOTE: if it needs statements first, like a map read storing its key, the expression becomes an `if`.
fn (c &Cat) rewrite_lazy_right(id ast.ExprId, e ast.Expr) {
	a := c.fn_ctx.unit.code_ast
	infix :: e.data.infix
	saved :: c.fn_ctx.pre_stmts
	c.fn_ctx.pre_stmts = []ast.StmtId{@allocator: c.fn_ctx.unit.code_ast.allocator}
	c.rewrite_expr(infix.right)
	pre := c.fn_ctx.pre_stmts
	c.fn_ctx.pre_stmts = saved
	if pre.len == 0 {
		return
	}
	pos := e.pos
	scope := c.cur_scope()
	bool_type := c.ts.add_primitive(.bool)
	pre << c.make_expr_stmt(infix.right, pos)
	lazy :: c.make_block(pre, scope, true, pos)
	short :: c.make_block(c.make_stmts(c.make_expr_stmt(c.make_bool(infix.operator.kind == .or, pos), pos)), scope, true, pos)
	a.set_expr(id, ast.Expr{
		kind: .if_expr
		pos:  pos
		data: ast.ExprData{
			if: ast.IfExprData{
				is_expr: true
				cond:    infix.left
				body:    if infix.operator.kind == .and { lazy } else { short }
				else_id: if infix.operator.kind == .and { short } else { lazy }
			}
		}
	})
	c.set_type(id, bool_type)
}

// array_view returns a temporary `[]T` of fixed array `expr_id` of type `fixed_type`.
fn (c &Cat) array_view(expr_id ast.ExprId, fixed_type types.TypeId, pos w.Pos) ast.ExprId {
	rec :: c.ts.get(fixed_type).data.fa
	elem_type := rec.value_type
	arr_type := c.ts.add_array(elem_type)
	fixed_expr := expr_id
	if c.fn_ctx.unit.code_ast.expr_kind(expr_id) != .ident {
		fixed_expr = c.make_tmp_decl('fa_', expr_id, fixed_type, pos)
	}
	data := c.make_prefix(.amp, '&', c.make_index(fixed_expr, c.make_int(0, .int, pos), elem_type, pos), c.type_of_ref(elem_type), pos)
	init := c.make_expr(ast.Expr{
		kind: .struct_init
		pos:  pos
		data: ast.ExprData{
			struct_ini: ast.StructInitData{
				value:           w.c_builtin_array_ident
				origin_scope_id: w.c_global_ident
				kvs:             c.make_fields(w.c_array_data_field, data, w.c_array_len_field, c.make_int(rec.len, .int, pos), w.c_array_cap_field, c.make_int(rec.len, .int, pos), w.c_array_elem_size_field, c.type_size_expr(elem_type, pos))
			}
		}
	}, c.type_of_builtin(w.c_builtin_array_ident))
	return c.make_tmp_decl('view_', init, arr_type, pos)
}

// make_index returns `left[index]`.
fn (c &Cat) make_index(left ast.ExprId, index ast.ExprId, tid types.TypeId, pos w.Pos) ast.ExprId {
	return c.make_expr(ast.Expr{
		kind: .index
		pos:  pos
		data: ast.ExprData{index: ast.IndexData{left: left, right: index}}
	}, tid)
}

// make_fields returns struct literal fields of `key, value` pairs.
fn (c &Cat) make_fields(key0 string, value0 ast.ExprId, key1 string, value1 ast.ExprId, key2 string, value2 ast.ExprId, key3 string, value3 ast.ExprId) []ast.KeyValue {
	a := c.fn_ctx.unit.code_ast
	out := []ast.KeyValue{cap: 4, @allocator: a.allocator}
	scope := c.cur_scope()
	out << ast.gen_string_key_value_expr(a, key0, scope, value0)
	out << ast.gen_string_key_value_expr(a, key1, scope, value1)
	out << ast.gen_string_key_value_expr(a, key2, scope, value2)
	out << ast.gen_string_key_value_expr(a, key3, scope, value3)
	return out
}

// type_zero_value returns zero value of `tid`, including struct defaults.
fn (c &Cat) type_zero_value(tid types.TypeId, pos w.Pos) ast.ExprId {
	a := c.fn_ctx.unit.code_ast
	if c.type_kind(tid) == .fn_type && c.type_ref_count(tid) == 0 {
		return c.make_expr(ast.Expr{kind: .nil_lit, pos: pos}, tid)
	}
	if c.type_ref_count(tid) > 0 {
		return c.make_cast(c.make_expr(ast.Expr{kind: .nil_lit, pos: pos}, c.ts.tid_nil()), tid, pos)
	}
	prim := c.type_prim(tid)
	if prim == .bool {
		return c.make_bool(false, pos)
	}
	if prim != .unknown {
		zero := c.make_int(0, prim, pos)
		if prim.is_float() {
			a.expr_ref(zero).data.lit.lit_kind = .float
			a.expr_ref(zero).data.lit.value = '0.0'
		}
		c.set_type(zero, tid)
		return zero
	}
	kind :: c.type_kind(tid)
	match kind {
		.string_type {
			return c.make_string('', pos)
		}
		.enum_type {
			rec := c.ts.get(c.type_of_unaliased(tid)).data.en
			value := if rec.enum_fields.len > 0 { rec.enum_fields[0].value } else { i64(0) }
			return c.make_cast(c.make_int(value, rec.as_prim, pos), tid, pos)
		}
		.array {
			elem_type :: c.type_of_elem(c.type_of_unaliased(tid))
			init := c.make_expr(ast.Expr{
				kind: .array_init
				pos:  pos
				data: ast.ExprData{array_ini: ast.ArrayInitData{tid: elem_type}}
			}, tid)
			c.rewrite_expr(init)
			return init
		}
		.map_type {
			rec := c.ts.get(c.type_of_unaliased(tid)).data.mp
			init := c.make_expr(ast.Expr{
				kind: .map_init
				pos:  pos
				data: ast.ExprData{map_ini: ast.MapInitData{key_tid: rec.key_type, value_tid: rec.value_type}}
			}, tid)
			c.rewrite_expr(init)
			return init
		}
		.fixed_array {
			init := c.make_expr(ast.Expr{
				kind: .array_init
				pos:  pos
				data: ast.ExprData{array_ini: ast.ArrayInitData{tid: c.type_of_unaliased(tid), is_fixed: true}}
			}, tid)
			c.rewrite_expr(init)
			return init
		}
		.struct_type, .union_type {
			rec :: c.ts.get(c.type_of_unaliased(tid)).data.st
			init := c.make_expr(ast.Expr{
				kind: .struct_init
				pos:  pos
				data: ast.ExprData{
					struct_ini: ast.StructInitData{
						value:           rec.ident
						origin_scope_id: rec.scope_id
						kvs:             []ast.KeyValue{@allocator: a.allocator}
					}
				}
			}, tid)
			c.rewrite_expr(init)
			return init
		}
		else {
			panic('(${@code.file}:${@code.line}) unexpected zero value of `${c.type_source_name(tid)}` (`${kind}`)')
		}
	}
	return c.make_expr(ast.Expr{kind: .nil_lit, pos: pos}, c.ts.tid_nil())
}

// rewrite_enum_value rewrites `.field` into `Enum.field`.
fn (c &Cat) rewrite_enum_value(id ast.ExprId, e ast.Expr) {
	a := c.fn_ctx.unit.code_ast
	tid := c.type_of_unaliased(c.type_of(id))
	rec :: c.ts.get(tid).data.en
	left :: c.make_ident(rec.ident, rec.scope_id, tid, e.pos)
	a.set_expr(id, ast.Expr{
		kind: .member
		pos:  e.pos
		data: ast.ExprData{ident: ast.IdentData{value: e.data.ident.value, scope_id: e.data.ident.scope_id, left: left}}
	})
	for field in rec.enum_fields {
		if field.ident == e.data.ident.value {
			c.set_member_access(id, facts.Access{
				kind:          .enum_value
				enum_ident:    rec.ident
				enum_value:    field.value
				type_scope_id: rec.scope_id
			})
		}
	}
}

// rewrite_struct_init fills omitted fields with their defaults and expands `...src`.
fn (c &Cat) rewrite_struct_init(id ast.ExprId, e ast.Expr) {
	a := c.fn_ctx.unit.code_ast
	init_data :: e.data.struct_ini
	tid := c.type_of(id)
	struct_type := c.type_of_struct(tid)
	if struct_type <= 0 || c.type_prim(tid) != .unknown || c.type_ref_count(tid) > 0 {
		only_alloc := true
		for field_init in init_data.kvs {
			if a.expr(field_init.key).data.ident.value != w.c_at_allocator_key {
				only_alloc = false
			}
		}
		if only_alloc && tid > 0
			&& (c.type_prim(tid) != .unknown || c.type_kind(tid) == .enum_type || c.type_ref_count(tid) > 0) {
			// `T{}` of a `$T` that is not a struct, or is a reference, is its zero value
			a.set_expr(id, a.expr(c.type_zero_value(tid, e.pos)))
			return
		}
		for field_init in init_data.kvs {
			c.rewrite_expr(field_init.value)
		}
		return
	}
	rec := c.ts.get(struct_type).data.st
	is_context :: rec.ident == w.c_builtin_context_ident && rec.scope_id == w.c_global_ident
	kvs := []ast.KeyValue{cap: int(rec.fields.len), @allocator: a.allocator}
	spread := ast.c_nothing
	for field_init in init_data.kvs {
		key :: a.expr(field_init.key).data.ident.value
		if key == w.c_spread_init_key {
			spread = field_init.value
			continue
		}
		if key == w.c_at_allocator_key && !is_context {
			continue
		}
		c.rewrite_expr(field_init.value)
		kvs << field_init
	}
	src := ast.c_nothing
	if spread != ast.c_nothing {
		c.rewrite_expr(spread)
		src = spread
		if a.expr_kind(spread) != .ident {
			src = c.make_tmp_decl('spread_', spread, tid, e.pos)
		}
	}
	if rec.is_foreign || c.ts.kind_of(struct_type) == .union_type {
		// NOTE: a union contains one of its fields, the others are not filled in. An empty union literal
		// takes the first field with a default value.
		if c.ts.kind_of(struct_type) == .union_type && kvs.len == 0 && src == ast.c_nothing {
			for field in rec.fields {
				if field.default_expr != 0 {
					kvs << ast.gen_string_key_value_expr(a, field.ident, c.cur_scope(), c.copy_default(struct_type, field.default_expr, field.tid, e.pos))
					break
				}
			}
		}
		a.expr_ref(id).data.struct_ini.kvs = kvs
		return
	}
	for field in rec.fields {
		if has_key(a, kvs, field.ident) {
			continue
		}
		value := ast.c_nothing
		if src != ast.c_nothing {
			src_expr :: a.expr(src)
			value = c.make_member(c.make_ident(src_expr.data.ident.value, src_expr.data.ident.scope_id, c.type_of(src), e.pos), field.ident, c.cur_scope(), field.tid, e.pos)
		} else if field.default_expr != 0 {
			value = c.copy_default(struct_type, field.default_expr, field.tid, e.pos)
		} else if c.has_nonzero_zero_value(field.tid) {
			value = c.type_zero_value(field.tid, e.pos)
		}
		if value != ast.c_nothing {
			kvs << ast.gen_string_key_value_expr(a, field.ident, c.cur_scope(), value)
		}
	}
	a.expr_ref(id).data.struct_ini.kvs = kvs
}

// has_key returns `true` if field `ident` is set in `kvs`.
fn has_key(a &ast.Ast, kvs []ast.KeyValue, ident string) bool {
	for field_init in kvs {
		if a.expr(field_init.key).data.ident.value == ident {
			return true
		}
	}
	return false
}

// has_nonzero_zero_value returns `true` if zero value of field type `tid` is not all zero bytes, like containers and enums.
fn (c &Cat) has_nonzero_zero_value(tid types.TypeId) bool {
	if c.type_ref_count(tid) > 0 {
		return false
	}
	kind :: c.type_kind(tid)
	if kind == .array || kind == .map_type {
		return true
	}
	if kind == .enum_type {
		rec := c.ts.get(c.type_of_unaliased(tid)).data.en
		return rec.enum_fields.len > 0 && rec.enum_fields[0].value != 0
	}
	if kind == .struct_type {
		rec :: c.ts.get(c.type_of_unaliased(tid)).data.st
		if rec.is_foreign {
			return false
		}
		for field in rec.fields {
			if field.default_expr != 0 || c.has_nonzero_zero_value(field.tid) {
				return true
			}
		}
	}
	return false
}

// copy_default returns a checked and rewritten copy of default value `default_expr` of a field of `struct_type`.
fn (c &Cat) copy_default(struct_type types.TypeId, default_expr u32, field_type types.TypeId, pos w.Pos) ast.ExprId {
	rec :: c.ts.get(struct_type).data.st
	src :: c.unit_of_scope(rec.scope_id)
	a := c.fn_ctx.unit.code_ast
	copy := a.copy_expr_from(src.code_ast, default_expr)
	saved_scope :: c.fn_ctx.scope_id
	saved_locals :: c.fn_ctx.locals
	c.fn_ctx.locals = []Local{@allocator: c.allocator}
	saved_env :: c.poly_env
	decl_type :: c.type_of_declaration(struct_type)
	if decl_type in c.struct_instances {
		// a field default of an instance uses its type arguments
		c.poly_env = c.struct_instances[decl_type].env
	}
	tid := c.check_expr(copy, field_type)
	c.check_value_type(copy, tid, field_type, '')
	c.poly_env = saved_env
	c.fn_ctx.locals = saved_locals
	c.fn_ctx.scope_id = saved_scope
	c.rewrite_expr(copy)
	return copy
}

// rewrite_string_inter rewrites `'a${x}b'` into a `__str_join_and_free` call of its parts.
fn (c &Cat) rewrite_string_inter(id ast.ExprId, e ast.Expr) {
	a := c.fn_ctx.unit.code_ast
	inter := a.sinter_data(e)
	pos := e.pos
	if c.fn_ctx.is_in_const {
		// NOTE: an interpolation of constants in a constant is a literal, elsewhere an interpolation allocates its
		// text and the program may free it
		if const_text := c.const_string_inter(inter) {
			a.set_expr(id, a.expr(c.make_string(const_text, pos)))
			return
		}
	}
	string_type := c.ts.tid_string()
	parts := []ast.ExprId{cap: int(inter.strs.len + inter.exprs.len), @allocator: a.allocator}
	to_free := []ast.ExprId{@allocator: a.allocator}
	for i, text in inter.strs {
		if text != '' {
			parts << c.make_string(text, pos)
		}
		if i < int(inter.exprs.len) {
			expr_id := inter.exprs[i]
			c.rewrite_expr(expr_id)
			fmt := if i < int(inter.fmts.len) { inter.fmts[i] } else { '' }
			expr_type := c.type_of(expr_id)
			if c.is_string(expr_type) && fmt == '' {
				parts << expr_id
				continue
			}
			if fmt == '' && c.type_ref_count(expr_type) == 1 && c.type_of_struct(expr_type) > 0 && !c.is_string(expr_type) {
				parts << c.make_string('&', pos)
			}
			to_free << c.make_int(i64(parts.len), .int, pos)
			parts << c.make_str_expr(expr_id, expr_type, fmt, pos)
		}
	}
	allocator := ast.c_nothing
	if inter.at_expr != ast.c_nothing {
		c.rewrite_expr(inter.at_expr)
		allocator = inter.at_expr
	} else {
		allocator = c.type_zero_value(c.allocator_type(), pos)
	}
	parts_type := c.ts.add_fixed_array(string_type, int(parts.len), 0)
	parts_init := c.make_expr(ast.Expr{
		kind: .array_init
		pos:  pos
		data: ast.ExprData{array_ini: ast.ArrayInitData{tid: parts_type, exprs: parts, is_fixed: true}}
	}, parts_type)
	if to_free.len == 0 {
		call := c.make_builtin_call('__str_join', c.make_args(parts_init, allocator), pos)
		a.set_expr(id, a.expr(call))
		c.set_type(id, string_type)
		return
	}
	free_type := c.ts.add_fixed_array(c.ts.add_primitive(.int), int(to_free.len), 0)
	free_init := c.make_expr(ast.Expr{
		kind: .array_init
		pos:  pos
		data: ast.ExprData{array_ini: ast.ArrayInitData{tid: free_type, exprs: to_free, is_fixed: true}}
	}, free_type)
	call := c.make_builtin_call('__str_join_and_free', c.make_args(parts_init, free_init, allocator), pos)
	a.set_expr(id, a.expr(call))
	c.set_type(id, string_type)
}

// const_string_inter returns text of an interpolation of constants only, without allocator, format or
// float, or `none`.
fn (c &Cat) const_string_inter(inter &ast.StringInterData) ?string {
	if inter.at_expr != ast.c_nothing || inter.exprs.len == 0 {
		return none
	}
	for fmt in inter.fmts {
		if fmt != '' {
			return none
		}
	}
	unit := c.fn_ctx.unit
	out := ''
	for i, part in inter.strs {
		out = '${out}${part}'@(c.allocator)
		if i < inter.exprs.len {
			// only constants and literals, anything else would run at compile time
			expr :: unit.code_ast.expr(inter.exprs[i])
			if !(expr.kind == .ident || expr.kind == .basic_lit || (expr.kind == .member && unit.code_ast.expr_kind(expr.data.ident.left) == .ident)) {
				return none
			}
			value := c.make_comptime_value_eval(unit, inter.scope_id, inter.exprs[i], false) or { return none }
			if value.kind != .string && value.kind != .int && value.kind != .bool {
				return none
			}
			out = '${out}${c.comptime_value_string(value)}'@(c.allocator)
		}
	}
	return out
}

// make_str_expr returns `x.str()` for value `expr_id` of type `tid`, formatted by `fmt` if set.
fn (c &Cat) make_str_expr(expr_id ast.ExprId, tid types.TypeId, fmt string, pos w.Pos) ast.ExprId {
	if fmt != '' {
		return c.fmt_value(expr_id, tid, fmt, pos)
	}
	return c.make_str_call(expr_id, tid, pos)
}

// make_str_call returns `x.str()` for value `expr_id` of type `tid`.
fn (c &Cat) make_str_call(expr_id ast.ExprId, tid types.TypeId, pos w.Pos) ast.ExprId {
	a := c.fn_ctx.unit.code_ast
	if c.type_ref_count(tid) == 0 && c.ts.kind_of(c.type_of_unaliased(tid)) == .fn_type {
		// a fn value prints as its type
		return c.make_string(c.type_source_name(tid), pos)
	}
	method := c.find_method(tid, w.c_str_method) or {
		c.error('type `${c.type_source_name(tid)}` has no `str()` method'@error, pos)
		return c.make_string('', pos)
	}
	c.use_decl(method)
	fnt :: c.ts.get(method.tid).data.fnt
	callee := c.make_member(expr_id, w.c_str_method, c.cur_scope(), method.tid, pos)
	c.set_member_access(callee, facts.Access{
		kind:            .method
		method_scope_id: method.key
		type_scope_id:   facts.parent_scope_id(method.key)
		target_scope_id: method.key
	})
	recv := c.adapt_refs(expr_id, tid, c.type_ref_count(fnt.params[0].tid))
	if recv != expr_id && a.expr_kind(recv) == .prefix && a.expr(recv).data.prefix.operator.kind == .amp {
		c.rewrite_addr_of(recv)
	}
	args := c.make_args(recv)
	for i := 1; i < int(fnt.params.len); i++ {
		args << c.type_zero_value(fnt.params[i].tid, pos)
	}
	return c.make_expr(ast.Expr{
		kind: .call
		pos:  pos
		data: ast.ExprData{
			call: ast.CallData{
				left:                 callee
				exprs:                args
				scope_id:             c.cur_scope()
				is_receiver_injected: true
			}
		}
	}, c.ts.tid_string())
}

// rewrite_assert rewrites `assert cond, msg` into `if !cond { __assert_failed(...) }`.
fn (c &Cat) rewrite_assert(sid ast.StmtId, st ast.Stmt) {
	a := c.fn_ctx.unit.code_ast
	assert_data :: st.data.es
	pos := st.pos
	if c.build_env.prod && st.data.es.report == .exit {
		a.set_stmt(sid, ast.Stmt{kind: .semicolon, pos: pos})
		return
	}
	c.rewrite_expr(assert_data.expr)
	bool_type := c.ts.add_primitive(.bool)
	input :: c.facts.get_input(pos.input_id) or { w.Input{} }
	file := if input.type == .file { os_file_name(input.source) } else { '' }
	loc := '${file}:${pos.line}'@(a.allocator)
	// a failing comparison prints its operands, each evaluated once
	left_str := c.make_string('', pos)
	right_str := c.make_string('', pos)
	// statements only the failure message needs are computed in its block, not for all passing asserts
	outer_pre := c.fn_ctx.pre_stmts
	fail_pre := []ast.StmtId{@allocator: a.allocator}
	in_fail := false
	cond_expr := a.expr(assert_data.expr)
	if cond_expr.kind == .infix && cond_expr.data.infix.operator.kind.is_cmp_operator() {
		left_type := c.type_of_default(c.type_of(cond_expr.data.infix.left))
		right_type := c.type_of_default(c.type_of(cond_expr.data.infix.right))
		if c.is_printable_operand(left_type) && c.is_printable_operand(right_type) {
			left_tmp := c.make_tmp_decl('assert_l_', c.cast_assert_operand(cond_expr.data.infix.left, left_type), left_type, pos)
			right_tmp := c.make_tmp_decl('assert_r_', c.cast_assert_operand(cond_expr.data.infix.right, right_type), right_type, pos)
			cond_ref := a.expr_ref(assert_data.expr)
			cond_ref.data.infix.left = left_tmp
			cond_ref.data.infix.right = right_tmp
			left_ident :: a.expr(left_tmp).data.ident
			right_ident :: a.expr(right_tmp).data.ident
			outer_pre = c.fn_ctx.pre_stmts
			c.fn_ctx.pre_stmts = fail_pre
			in_fail = true
			left_str = c.make_ident(left_ident.value, left_ident.scope_id, left_type, pos)
			if !c.is_string(left_type) {
				left_str = c.make_str_expr(left_str, left_type, '', pos)
			}
			right_str = c.make_ident(right_ident.value, right_ident.scope_id, right_type, pos)
			if !c.is_string(right_type) {
				right_str = c.make_str_expr(right_str, right_type, '', pos)
			}
		}
	}
	if !in_fail {
		outer_pre = c.fn_ctx.pre_stmts
		c.fn_ctx.pre_stmts = fail_pre
	}
	msg := if assert_data.message != ast.c_nothing { assert_data.message } else { c.make_string('', pos) }
	if assert_data.message != ast.c_nothing {
		c.rewrite_expr(assert_data.message)
	}
	fail_pre = c.fn_ctx.pre_stmts
	c.fn_ctx.pre_stmts = outer_pre
	report :: st.data.es.report
	body_stmts := []ast.StmtId{cap: int(fail_pre.len) + 2, @allocator: a.allocator}
	for fail_sid in fail_pre {
		body_stmts << fail_sid
	}
	if report == .exit {
		fail := c.make_builtin_call(w.c_assert_failed_fn, c.make_args(c.make_string(loc, pos), c.make_string(assert_data.fn_name, pos), c.make_string(assert_data.src, pos), left_str, right_str, msg), pos)
		body_stmts << c.make_expr_stmt(fail, pos)
	} else {
		// the `test` module reports failures in a `_test.w` file, a `test_` fn returns
		name := if report == .test_exit { 'assert_fail_exit' } else { 'assert_fail' }
		fail := c.make_module_fn_call('test', name, c.make_args(c.make_int(pos.line, .int, pos), c.make_string(assert_data.fn_name, pos), c.make_string(assert_data.src, pos), left_str, right_str, msg), pos)
		body_stmts << c.make_expr_stmt(fail, pos)
		if report == .test_return {
			body_stmts << c.make_stmt(ast.Stmt{
				kind: .return_stmt
				pos:  pos
			})
		}
	}
	body := c.make_block(body_stmts, c.cur_scope(), true, pos)
	cond := c.make_prefix(.not, '!', c.make_expr(ast.Expr{kind: .group, pos: pos, data: ast.ExprData{group: ast.GroupData{left: assert_data.expr}}}, bool_type), bool_type, pos)
	a.set_stmt(sid, a.stmt(c.make_if_stmt(cond, body, ast.c_nothing, pos)))
}

// cast_assert_operand returns `cast_if_needed` of an assert operand, or the operand itself if it is an untyped `bool`.
fn (c &Cat) cast_assert_operand(expr_id ast.ExprId, tid types.TypeId) ast.ExprId {
	if c.type_prim(c.type_of(expr_id)) == .untyped_bool {
		return expr_id
	}
	return c.cast_if_needed(expr_id, tid)
}

// is_printable_operand returns `true` if an assert operand of type `tid` is printed, like numbers, `bool`,
// strings, runes and enum values.
fn (c &Cat) is_printable_operand(tid types.TypeId) bool {
	if tid <= 0 || c.type_ref_count(tid) > 0 {
		return false
	}
	kind :: c.type_kind(tid)
	return kind == .primitive || kind == .string_type || kind == .enum_type || kind == .rune_type
}

// rewrite_for rewrites loops, `for x in ...` becomes an index loop.
fn (c &Cat) rewrite_for(sid ast.StmtId, st ast.Stmt) {
	a := c.fn_ctx.unit.code_ast
	for_data :: st.data.for
	match for_data.style {
		.for, .while {
			if for_data.init != ast.c_nothing {
				c.rewrite_stmt(for_data.init)
			}
			saved :: c.fn_ctx.pre_stmts
			c.fn_ctx.pre_stmts = []ast.StmtId{@allocator: c.fn_ctx.unit.code_ast.allocator}
			for pre_sid in for_data.prelude {
				c.rewrite_stmt(pre_sid)
			}
			c.rewrite_expr(for_data.cond)
			if c.fn_ctx.pre_stmts.len > 0 {
				prelude := []ast.StmtId{cap: int(for_data.prelude.len + c.fn_ctx.pre_stmts.len), @allocator: a.allocator}
				for pre_sid in for_data.prelude {
					prelude << pre_sid
				}
				for pre_sid in c.fn_ctx.pre_stmts {
					prelude << pre_sid
				}
				a.stmt_ref(sid).data.for.prelude = prelude
			}
			// the increment runs in all iterations, so the statements it needs can not go in front of the loop
			c.fn_ctx.pre_stmts = []ast.StmtId{@allocator: c.fn_ctx.unit.code_ast.allocator}
			if for_data.incr != ast.c_nothing {
				c.rewrite_discarded_expr(for_data.incr)
			}
			incr_pre := c.fn_ctx.pre_stmts
			c.fn_ctx.pre_stmts = saved
			if incr_pre.len > 0 {
				c.move_incr_into_prelude(sid, incr_pre, st.pos)
			}
			c.rewrite_block(for_data.stmt_body)
		}
		.for_in_range {
			c.rewrite_expr(for_data.cond)
			c.rewrite_expr(for_data.incr)
			c.rewrite_block(for_data.stmt_body)
		}
		.for_in_array {
			c.rewrite_for_in(sid, st)
		}
	}
}

// move_incr_into_prelude moves increment of `for` loop `sid` and the statements `incr_pre` it needs into the loop
// prelude, which runs before the condition of all iterations and after a `continue`.
fn (c &Cat) move_incr_into_prelude(sid ast.StmtId, incr_pre []ast.StmtId, pos w.Pos) {
	a := c.fn_ctx.unit.code_ast
	for_data :: a.stmt(sid).data.for
	scope := c.cur_scope()
	bool_type := c.ts.add_primitive(.bool)
	flag := c.tmp_name('for_next_')
	c.fn_ctx.pre_stmts << c.make_decl(flag, c.make_bool(false, pos), bool_type, scope, pos)
	step := []ast.StmtId{cap: int(incr_pre.len) + 1, @allocator: a.allocator}
	for pre_sid in incr_pre {
		step << pre_sid
	}
	step << c.make_expr_stmt(for_data.incr, pos)
	first := []ast.StmtId{cap: 1, @allocator: a.allocator}
	first << c.make_assign_stmt(c.make_ident(flag, scope, bool_type, pos), c.make_bool(true, pos), pos)
	guard :: c.make_if_stmt(c.make_ident(flag, scope, bool_type, pos), c.make_block(step, scope, false, pos), c.make_block(first, scope, false, pos), pos)
	prelude := []ast.StmtId{cap: int(for_data.prelude.len) + 1, @allocator: a.allocator}
	prelude << guard
	for pre_sid in for_data.prelude {
		prelude << pre_sid
	}
	for_ref := a.stmt_ref(sid)
	for_ref.data.for.prelude = prelude
	for_ref.data.for.incr = ast.c_nothing
}

// rewrite_for_in_array_literal_to_fixed rewrites the array literal of `for x in [a, b]` to a fixed array literal.
fn (c &Cat) rewrite_for_in_array_literal_to_fixed(id ast.ExprId) {
	// dynamic array literals are not automatically freed - but since it's a litral we can just use a fixed-size array instead
	a := c.fn_ctx.unit.code_ast
	e :: a.expr(id)
	if e.kind != .array_init {
		return
	}
	init :: e.data.array_ini
	// literal has elements so parser sets `len`
	if init.is_fixed || init.exprs.len == 0 || init.init_id != ast.c_nothing || init.cap_id != ast.c_nothing
		|| init.alloc_id != ast.c_nothing {
		return
	}
	tid :: c.type_of(id)
	base :: c.type_of_unaliased(tid)
	if c.type_ref_count(tid) > 0 || c.ts.kind_of(base) != .array {
		return
	}
	fixed_tid :: c.ts.add_fixed_array(c.type_of_elem(base), int(init.exprs.len), u32(0))
	a.expr_ref(id).data.array_ini.is_fixed = true
	a.expr_ref(id).data.array_ini.tid = fixed_tid
	c.set_type(id, fixed_tid)
}

// rewrite_for_in rewrites `for k, v in x { }` into an index loop over `x`.
fn (c &Cat) rewrite_for_in(sid ast.StmtId, st ast.Stmt) {
	a := c.fn_ctx.unit.code_ast
	for_data := st.data.for
	pos := st.pos
	c.rewrite_for_in_array_literal_to_fixed(for_data.cond)
	c.rewrite_expr(for_data.cond)
	iter_type := c.type_of(for_data.cond)
	base := c.type_of_unaliased(c.ts.with_refs(iter_type, 0))
	int_type := c.ts.add_primitive(.int)
	bool_type := c.ts.add_primitive(.bool)
	scope := c.cur_scope()
	body_scope := a.stmt(for_data.stmt_body).data.block.scope_id
	arr := for_data.cond
	arr_type := iter_type
	is_tmp_arr :: a.expr_kind(arr) != .ident
	is_map :: c.ts.kind_of(base) == .map_type
	if is_tmp_arr && is_map {
		// fix so we do not use a copy of the map "header" so calling e.g. `.delete` on the map works
		arr = c.map_ref(arr)
		arr_type = c.type_of(arr)
		arr = c.make_tmp_decl('for_map_', arr, arr_type, pos)
	} else if is_tmp_arr {
		arr = c.make_tmp_decl('for_arr_', arr, iter_type, pos)
	}
	arr_ident :: a.expr(arr).data.ident
	len_expr := ast.c_nothing
	if is_map {
		len_expr = c.make_builtin_call('__map_kv_len', c.make_args(c.map_ref(c.make_ident(arr_ident.value, arr_ident.scope_id, arr_type, pos))), pos)
	} else if c.ts.kind_of(base) == .fixed_array {
		len_expr = c.make_int(c.ts.get(base).data.fa.len, .int, pos)
	} else {
		len_expr = c.make_member(c.make_ident(arr_ident.value, arr_ident.scope_id, arr_type, pos), w.c_array_len_field, arr_ident.scope_id, int_type, pos)
		if c.ts.kind_of(base) != .array {
			len_expr = c.make_cast(len_expr, int_type, pos)
		}
	}
	len_tmp := c.make_tmp_decl('for_len_', len_expr, int_type, pos)
	index_ident := if for_data.key_ident != '' && for_data.key_ident != w.c_ignore_ident && !is_map { for_data.key_ident } else { c.tmp_name('for_i_') }
	init :: c.make_decl(index_ident, c.make_int(0, .int, pos), int_type, body_scope, pos)
	cond :: c.make_infix(.lt, '<', c.make_ident(index_ident, body_scope, int_type, pos), c.make_ident(a.expr(len_tmp).data.ident.value, scope, int_type, pos), bool_type, pos)
	incr :: c.make_expr(ast.Expr{
		kind: .assign
		pos:  pos
		data: ast.ExprData{
			infix: ast.InfixData{
				left:     c.make_ident(index_ident, body_scope, int_type, pos)
				operator: op_token(.assign, '=', pos)
				right:    c.make_infix(.plus, '+', c.make_ident(index_ident, body_scope, int_type, pos), c.make_int(1, .int, pos), int_type, pos)
			}
		}
	}, 0)
	head := []ast.StmtId{cap: 4, @allocator: a.allocator}
	if is_map {
		map_data :: c.ts.get(base).data.mp
		skip := c.make_prefix(.not, '!', c.make_builtin_call('__map_kv_has_index', c.make_args(c.map_ref(c.make_ident(arr_ident.value, arr_ident.scope_id, arr_type, pos)), c.make_ident(index_ident, body_scope, int_type, pos)), pos), bool_type, pos)
		cont := c.make_stmt(ast.Stmt{kind: .continue_stmt, pos: pos, data: ast.StmtData{scoperef: ast.ScopeRefData{scope_id: scope}}})
		head << c.make_if_stmt(skip, c.make_block(c.make_stmts(cont), scope, true, pos), ast.c_nothing, pos)
		if for_data.key_ident != '' && for_data.key_ident != w.c_ignore_ident {
			key_ptr := c.make_builtin_call('__map_kv_key', c.make_args(c.map_ref(c.make_ident(arr_ident.value, arr_ident.scope_id, arr_type, pos)), c.make_ident(index_ident, body_scope, int_type, pos)), pos)
			key_value := c.make_prefix(.star, '*', c.make_cast(key_ptr, c.type_of_ref(map_data.key_type), pos), map_data.key_type, pos)
			head << c.make_decl(for_data.key_ident, key_value, map_data.key_type, body_scope, pos)
		}
		if for_data.ident != '' && for_data.ident != w.c_ignore_ident {
			value_ptr := c.make_builtin_call('__map_kv_value', c.make_args(c.map_ref(c.make_ident(arr_ident.value, arr_ident.scope_id, arr_type, pos)), c.make_ident(index_ident, body_scope, int_type, pos)), pos)
			value := c.make_prefix(.star, '*', c.make_cast(value_ptr, c.type_of_ref(map_data.value_type), pos), map_data.value_type, pos)
			head << c.make_decl(for_data.ident, value, map_data.value_type, body_scope, pos)
		}
	} else if for_data.ident != '' && for_data.ident != w.c_ignore_ident {
		elem_type := c.type_of_elem(base)
		elem := c.make_index(c.make_ident(arr_ident.value, arr_ident.scope_id, arr_type, pos), c.make_ident(index_ident, body_scope, int_type, pos), elem_type, pos)
		a.expr_ref(elem).data.index.is_checked = is_tmp_arr && c.ts.kind_of(base) == .array
		head << c.make_decl(for_data.ident, elem, elem_type, body_scope, pos)
	}
	c.rewrite_block(for_data.stmt_body)
	body :: a.stmt(for_data.stmt_body).data.block.body
	new_body := []ast.StmtId{cap: int(head.len + body.len), @allocator: a.allocator}
	for child_sid in head {
		new_body << child_sid
	}
	for child_sid in body {
		new_body << child_sid
	}
	a.stmt_ref(for_data.stmt_body).data.block.body = new_body
	for_ref := a.stmt_ref(sid)
	for_ref.data.for.style = .for
	for_ref.data.for.init = init
	for_ref.data.for.cond = cond
	for_ref.data.for.incr = incr
	for_ref.data.for.ident = ''
	for_ref.data.for.key_ident = ''
}

// rewrite_array_init rewrites `[]T{...}` and `[a, b]` into `__new_array*` and pushes, and pads fixed array literals.
fn (c &Cat) rewrite_array_init(id ast.ExprId, e ast.Expr) {
	a := c.fn_ctx.unit.code_ast
	init_data := e.data.array_ini
	pos := e.pos
	for elem_id in init_data.exprs {
		c.rewrite_expr(elem_id)
	}
	c.rewrite_expr(init_data.init_id)
	c.rewrite_expr(init_data.len_id)
	c.rewrite_expr(init_data.cap_id)
	c.rewrite_expr(init_data.alloc_id)
	tid := c.type_of(id)
	if init_data.is_fixed {
		fixed_data :: c.ts.get(c.type_of_unaliased(tid)).data.fa
		if init_data.len_id != ast.c_nothing && a.expr_kind(init_data.len_id) != .basic_lit {
			// fixed-array length is a constant of the type
			a.delete_expr(init_data.len_id)
			len_id :: c.make_int(fixed_data.len, .int, pos)
			a.expr_ref(id).data.array_ini.len_id = len_id
		}
		if init_data.init_id == ast.c_nothing && int(init_data.exprs.len) < fixed_data.len {
			exprs := []ast.ExprId{cap: fixed_data.len, @allocator: a.allocator}
			for elem_id in init_data.exprs {
				exprs << elem_id
			}
			for int(exprs.len) < fixed_data.len {
				exprs << c.type_zero_value(fixed_data.value_type, pos)
			}
			a.expr_ref(id).data.array_ini.exprs = exprs
		}
		return
	}
	elem_type := c.type_of_elem(c.type_of_unaliased(tid))
	int_type := c.ts.add_primitive(.int)
	elem_count := int(init_data.exprs.len)
	if init_data.is_view && elem_count > 0 {
		fixed_type := c.ts.add_fixed_array(elem_type, elem_count, 0)
		fixed := c.make_expr(ast.Expr{
			kind: .array_init
			pos:  pos
			data: ast.ExprData{array_ini: ast.ArrayInitData{tid: fixed_type, exprs: init_data.exprs, is_fixed: true}}
		}, fixed_type)
		a.set_expr(id, a.expr(c.array_view(fixed, fixed_type, pos)))
		c.set_type(id, tid)
		return
	}
	len_expr := if init_data.len_id != ast.c_nothing && elem_count == 0 { c.cast_if_needed(init_data.len_id, int_type) } else { c.make_int(0, .int, pos) }
	cap_expr := if init_data.cap_id != ast.c_nothing { c.cast_if_needed(init_data.cap_id, int_type) } else { c.make_int(i64(elem_count), .int, pos) }
	size_expr := c.type_size_expr(elem_type, pos)
	kind_expr := c.make_int(0, .int, pos)
	call := ast.c_nothing
	init := init_data.init_id
	if init == ast.c_nothing && init_data.len_id != ast.c_nothing && elem_count == 0 {
		init = c.type_zero_value(elem_type, pos)
	}
	if init != ast.c_nothing {
		fill_ref := c.addr_of_tmp(c.cast_if_needed(init, elem_type), elem_type, 'arr_fill_', pos)
		if init_data.alloc_id != ast.c_nothing {
			call = c.make_builtin_call('__new_array_init_alloc', c.make_args(len_expr, cap_expr, size_expr, kind_expr, fill_ref, init_data.alloc_id), pos)
		} else {
			call = c.make_builtin_call('__new_array_init', c.make_args(len_expr, cap_expr, size_expr, kind_expr, fill_ref), pos)
		}
	} else if init_data.alloc_id != ast.c_nothing {
		zero := c.addr_of_tmp(c.type_zero_value(elem_type, pos), elem_type, 'arr_fill_', pos)
		call = c.make_builtin_call('__new_array_init_alloc', c.make_args(len_expr, cap_expr, size_expr, kind_expr, zero, init_data.alloc_id), pos)
	} else {
		call = c.make_builtin_call('__new_array', c.make_args(len_expr, cap_expr, size_expr, kind_expr), pos)
	}
	if elem_count == 0 {
		a.set_expr(id, a.expr(call))
		c.set_type(id, tid)
		return
	}
	if c.fn_ctx.target_expr == id {
		// elements of a global built in place are pushed by initializer statements
		a.set_expr(id, a.expr(call))
		c.set_type(id, tid)
		arr_ident := ast.IdentData{
			value:    c.fn_ctx.target_ident
			scope_id: c.cur_scope()
		}
		for elem_id in init_data.exprs {
			value_ref := c.addr_of_tmp(c.cast_if_needed(elem_id, elem_type), elem_type, 'arr_init_', pos)
			push := c.make_expr(ast.Expr{kind: .call, pos: pos}, 0)
			recv := c.make_ident(arr_ident.value, arr_ident.scope_id, tid, pos)
			c.call_method_in_place(push, recv, tid, '__push', [1]ast.ExprId{value_ref}, pos)
			// elements are pushed after the global is declared
			c.fn_ctx.post_stmts << c.make_expr_stmt(push, pos)
		}
		return
	}
	arr := c.make_tmp_decl('arr_', call, tid, pos)
	arr_ident :: a.expr(arr).data.ident
	for elem_id in init_data.exprs {
		value_ref :: c.addr_of_tmp(c.cast_if_needed(elem_id, elem_type), elem_type, 'arr_init_', pos)
		push := c.make_expr(ast.Expr{kind: .call, pos: pos}, 0)
		recv := c.make_ident(arr_ident.value, arr_ident.scope_id, tid, pos)
		c.call_method_in_place(push, recv, tid, '__push', [1]ast.ExprId{value_ref}, pos)
		c.fn_ctx.pre_stmts << c.make_expr_stmt(push, pos)
	}
	a.set_expr(id, a.expr(c.make_ident(arr_ident.value, arr_ident.scope_id, tid, pos)))
	c.set_type(id, tid)
}

// rewrite_map_init rewrites `#{k: v}` and `#[K]V{}` into `__new_map*` and `__map_set` calls.
fn (c &Cat) rewrite_map_init(id ast.ExprId, e ast.Expr) {
	a := c.fn_ctx.unit.code_ast
	init_data :: e.data.map_ini
	pos := e.pos
	tid := c.type_of(id)
	map_data :: c.ts.get(c.type_of_unaliased(tid)).data.mp
	kind := if c.is_string(map_data.key_type) { w.c_map_key_kind_string } else { w.c_map_key_kind_int }
	key_size := c.type_size_expr(map_data.key_type, pos)
	value_size := c.type_size_expr(map_data.value_type, pos)
	kind_expr := c.make_int(kind, .int, pos)
	call := ast.c_nothing
	if init_data.alloc_id != ast.c_nothing {
		c.rewrite_expr(init_data.alloc_id)
		call = c.make_builtin_call('__new_map_alloc', c.make_args(key_size, value_size, kind_expr, init_data.alloc_id), pos)
	} else {
		call = c.make_builtin_call('__new_map', c.make_args(key_size, value_size, kind_expr), pos)
	}
	if init_data.kvs.len == 0 {
		a.set_expr(id, a.expr(call))
		c.set_type(id, tid)
		return
	}
	map_ident := ast.IdentData{
		value:    c.fn_ctx.target_ident
		scope_id: c.cur_scope()
	}
	if c.fn_ctx.target_expr == id {
		a.set_expr(id, a.expr(call))
		c.set_type(id, tid)
	} else {
		map_tmp := c.make_tmp_decl('map_', call, tid, pos)
		map_ident = a.expr(map_tmp).data.ident
	}
	for pair in init_data.kvs {
		c.rewrite_expr(pair.key)
		c.rewrite_expr(pair.value)
		key_ref := c.addr_of_tmp(c.cast_if_needed(pair.key, map_data.key_type), map_data.key_type, 'mset_k_', pos)
		value_ref := c.addr_of_tmp(c.cast_if_needed(pair.value, map_data.value_type), map_data.value_type, 'mset_v_', pos)
		map_arg := c.make_prefix(.amp, '&', c.make_ident(map_ident.value, map_ident.scope_id, tid, pos), c.type_of_ref(tid), pos)
		set :: c.make_expr_stmt(c.make_builtin_call('__map_set', c.make_args(map_arg, key_ref, value_ref), pos), pos)
		if c.fn_ctx.target_expr == id {
			// entries are set after the global is declared
			c.fn_ctx.post_stmts << set
		} else {
			c.fn_ctx.pre_stmts << set
		}
	}
	if c.fn_ctx.target_expr != id {
		a.set_expr(id, a.expr(c.make_ident(map_ident.value, map_ident.scope_id, tid, pos)))
		c.set_type(id, tid)
	}
}

// is_heap_init_literal returns `true` if `&` of `id` allocates on the heap, `id` is a struct, array or map literal.
fn (c &Cat) is_heap_init_literal(id ast.ExprId) bool {
	e :: c.fn_ctx.unit.code_ast.expr(id)
	return match e.kind {
		.struct_init, .map_init { true }
		.array_init { !e.data.array_ini.is_fixed }
		else { false }
	}
}

// rewrite_heap_init rewrites `&T{...}`, `&[]T{...}` and `&#[K]V{...}` into `__heap_alloc(size, allocator)` and a
// store of the literal. An array or map header is allocated via the allocator of the array or map.
fn (c &Cat) rewrite_heap_init(id ast.ExprId, e ast.Expr) {
	a := c.fn_ctx.unit.code_ast
	init := e.data.prefix.right
	pos := e.pos
	tid := c.type_of(init)
	ptr_type := c.ts.with_refs(tid, c.type_ref_count(tid) + 1)
	allocator := ast.c_nothing
	init_expr :: a.expr(init)
	match init_expr.kind {
		.struct_init {
			for field_init in init_expr.data.struct_ini.kvs {
				if a.expr(field_init.key).data.ident.value == w.c_at_allocator_key {
					allocator = field_init.value
				}
			}
		}
		.array_init, .map_init {
			alloc_id :: if init_expr.kind == .array_init {
				init_expr.data.array_ini.alloc_id
			} else {
				init_expr.data.map_ini.alloc_id
			}
			if alloc_id != ast.c_nothing {
				// the literal and the header share one evaluation of the `@allocator:` value
				c.rewrite_expr(alloc_id)
				alloc_tmp := c.make_tmp_decl('alloc_', alloc_id, c.allocator_type(), pos)
				alloc_ident :: a.expr(alloc_tmp).data.ident
				allocator = c.make_ident(alloc_ident.value, alloc_ident.scope_id, c.allocator_type(), pos)
				init_alloc := c.make_ident(alloc_ident.value, alloc_ident.scope_id, c.allocator_type(), pos)
				if init_expr.kind == .array_init {
					a.expr_ref(init).data.array_ini.alloc_id = init_alloc
				} else {
					a.expr_ref(init).data.map_ini.alloc_id = init_alloc
				}
			}
		}
		else {
			panic('(${@code.file}:${@code.line}) unexpected heap init literal ${init_expr.kind}')
		}
	}
	if allocator == ast.c_nothing {
		c.mark_context_used()
		ctx_type := c.type_of_builtin(w.c_builtin_context_ident)
		ctx := c.make_expr(ast.Expr{kind: .context_expr, pos: pos}, ctx_type)
		allocator = c.make_member(ctx, w.c_allocator_field, c.cur_scope(), c.allocator_type(), pos)
	} else {
		c.rewrite_expr(allocator)
	}
	c.rewrite_expr(init)
	size := c.type_size_expr(tid, pos)
	mem_ptr := c.make_builtin_call(w.c_builtin_heap_alloc_fn, c.make_args(size, allocator), pos)
	ptr_tmp := c.make_tmp_decl('heap_', c.make_cast(mem_ptr, ptr_type, pos), ptr_type, pos)
	ptr_ident :: a.expr(ptr_tmp).data.ident
	target := c.make_prefix(.star, '*', c.make_ident(ptr_ident.value, ptr_ident.scope_id, ptr_type, pos), tid, pos)
	c.fn_ctx.pre_stmts << c.make_assign_stmt(target, init, pos)
	a.set_expr(id, a.expr(c.make_ident(ptr_ident.value, ptr_ident.scope_id, ptr_type, pos)))
	c.set_type(id, ptr_type)
}

// rewrite_addr_of rewrites `&x` of a value without own memory into the address of a temporary, and
// `&*p` into `p`.
fn (c &Cat) rewrite_addr_of(id ast.ExprId) {
	a := c.fn_ctx.unit.code_ast
	e :: a.expr(id)
	right_id := e.data.prefix.right
	right :: a.expr(right_id)
	match right.kind {
		.ident, .index, .context_expr {}
		.member {
			if !c.has_own_memory(right_id) {
				tmp := c.make_tmp_decl('addr_', right_id, c.type_of(right_id), e.pos)
				a.expr_ref(id).data.prefix.right = tmp
			}
		}
		.prefix {
			if right.data.prefix.operator.kind == .star {
				a.set_expr(id, a.expr(right.data.prefix.right))
				c.set_type(id, c.type_of(right.data.prefix.right))
			}
		}
		.group {
			inner := a.expr(right.data.group.left)
			if inner.kind == .prefix && inner.data.prefix.operator.kind == .star {
				a.set_expr(id, a.expr(inner.data.prefix.right))
				c.set_type(id, c.type_of(inner.data.prefix.right))
			} else if inner.kind !in [.ident, .member, .index]
				|| (inner.kind == .member && !c.has_own_memory(right.data.group.left)) {
				tmp := c.make_tmp_decl('addr_', right_id, c.type_of(right_id), e.pos)
				a.expr_ref(id).data.prefix.right = tmp
			}
		}
		else {
			tid := c.type_of(right_id)
			tmp :: c.make_tmp_decl('addr_', right_id, tid, e.pos)
			a.expr_ref(id).data.prefix.right = tmp
		}
	}
}

// has_own_memory returns `true` if `&` of member `id` points into a variable or behind a reference, not into the
// value a call returns.
fn (c &Cat) has_own_memory(id ast.ExprId) bool {
	a := c.fn_ctx.unit.code_ast
	e :: a.expr(id)
	return match e.kind {
		.ident, .index, .context_expr { true }
		.member { c.type_ref_count(c.type_of(e.data.ident.left)) > 0 || c.has_own_memory(e.data.ident.left) }
		.group { c.has_own_memory(e.data.group.left) }
		.prefix { e.data.prefix.operator.kind == .star }
		else { false }
	}
}

// rewrite_if_map_unwrap rewrites `if v := m[k] { } else { }` into a `__map_get_check` and a plain `if`.
fn (c &Cat) rewrite_if_map_unwrap(id ast.ExprId, e ast.Expr) {
	a := c.fn_ctx.unit.code_ast
	if_data := e.data.if
	index_expr :: a.expr(if_data.cond)
	c.rewrite_expr(index_expr.data.index.left)
	c.rewrite_expr(index_expr.data.index.right)
	pos := e.pos
	map_type := c.type_of_unaliased(c.ts.with_refs(c.type_of(index_expr.data.index.left), 0))
	map_data :: c.ts.get(map_type).data.mp
	key_ref := c.addr_of_tmp(c.cast_if_needed(index_expr.data.index.right, map_data.key_type), map_data.key_type, 'mget_k_', pos)
	voidptr_type := c.ts.with_refs(c.ts.tid_void(), 1)
	check := c.make_builtin_call('__map_get_check', c.make_args(c.map_ref(index_expr.data.index.left), key_ref), pos)
	value_ptr := c.make_tmp_decl('mget_r_', check, voidptr_type, pos)
	value_ptr_ident :: a.expr(value_ptr).data.ident
	bool_type := c.ts.add_primitive(.bool)
	nil_expr := c.make_expr(ast.Expr{kind: .nil_lit, pos: pos}, c.ts.tid_nil())
	cond :: c.make_infix(.ne, '!=', value_ptr, nil_expr, bool_type, pos)
	body_scope := a.stmt(if_data.body).data.block.scope_id
	val := c.make_prefix(.star, '*', c.make_cast(c.make_ident(value_ptr_ident.value, value_ptr_ident.scope_id, voidptr_type, pos), c.type_of_ref(map_data.value_type), pos), map_data.value_type, pos)
	c.rewrite_block(if_data.body)
	body :: a.stmt(if_data.body).data.block.body
	new_body := []ast.StmtId{cap: int(body.len) + 1, @allocator: a.allocator}
	new_body << c.make_decl(if_data.unwrap_ident, val, map_data.value_type, body_scope, pos)
	for child_sid in body {
		new_body << child_sid
	}
	a.stmt_ref(if_data.body).data.block.body = new_body
	c.rewrite_if_else_branches(id, if_data)
	if_ref := a.expr_ref(id)
	if_ref.data.if.cond = cond
	if_ref.data.if.unwrap_ident = ''
}

// rewrite_enum_cast rewrites `Enum(x)` of a value known only at run time into `__enum_from_int_<Enum>(x)`,
// which panics for values without a matching enum field.
fn (c &Cat) rewrite_enum_cast(id ast.ExprId, e ast.Expr) {
	tid := e.data.group.tid
	if c.type_ref_count(tid) > 0 || c.type_kind(tid) != .enum_type || e.data.group.is_generated {
		return
	}
	a := c.fn_ctx.unit.code_ast
	value_id := e.data.group.left
	inner := value_id
	for a.expr_kind(inner) == .group {
		inner = a.expr(inner).data.group.left
	}
	inner_kind :: a.expr_kind(inner)
	if inner_kind == .basic_lit || inner_kind == .enum_value {
		return
	}
	if c.type_kind(c.type_of(value_id)) == .enum_type {
		return
	}
	sym := c.enum_from_int_fn(c.type_of_unaliased(tid)) or { return }
	c.use_decl(sym)
	name := facts.last_scope_segment(sym.key)
	callee := c.make_ident(name, sym.decl_scope_id, sym.tid, e.pos)
	if sym.unit != c.fn_ctx.unit && sym.unit.key != '' {
		// a fn of another module is called through its module
		c.facts.add_module_alias(w.c_global_ident, sym.unit.key, sym.unit.key)
		callee = c.make_member(c.make_ident(sym.unit.key, c.cur_scope(), 0, e.pos), name, c.cur_scope(), sym.tid, e.pos)
	}
	call := c.make_call(callee, c.make_args(c.make_cast(value_id, c.ts.add_primitive(.i64), e.pos)), tid, e.pos)
	a.set_expr(id, a.expr(call))
}

// rewrite_lvalue rewrites assignment or push target `id`. A map element it reads is created if missing,
// so the write lands in the map.
fn (c &Cat) rewrite_lvalue(id ast.ExprId) {
	if id == ast.c_nothing {
		return
	}
	unit := c.fn_ctx.unit
	a := unit.code_ast
	if unit.rewritten_exprs.get(id) {
		return
	}
	e := a.expr(id)
	match e.kind {
		.index {
			base_type := c.type_of_unaliased(c.ts.with_refs(c.type_of(e.data.index.left), 0))
			if c.ts.kind_of(base_type) == .map_type && c.type_ref_count(c.type_of(e.data.index.left)) == 0
				&& e.data.index.or_block == ast.c_nothing {
				unit.rewritten_exprs.set(id)
				c.rewrite_map_elem(id, e, base_type)
				return
			}
			c.rewrite_lvalue(e.data.index.left)
		}
		.member {
			if c.type_ref_count(c.type_of(e.data.ident.left)) == 0 {
				c.rewrite_lvalue(e.data.ident.left)
			}
		}
		.group {
			c.rewrite_lvalue(e.data.group.left)
		}
		.ident, .prefix, .context_expr, .call {}
		else {
			panic('(${@code.file}:${@code.line}) unexpected assignment target `${e.kind}`')
		}
	}
	c.rewrite_expr(id)
}

// rewrite_map_elem replaces map read `m[k]` at `id` with the map element itself, created with zero value if missing.
fn (c &Cat) rewrite_map_elem(id ast.ExprId, e ast.Expr, map_type types.TypeId) {
	a := c.fn_ctx.unit.code_ast
	index :: e.data.index
	pos := e.pos
	c.rewrite_lvalue(index.left)
	c.rewrite_expr(index.right)
	map_data :: c.ts.get(map_type).data.mp
	value_type := map_data.value_type
	scope := c.cur_scope()
	voidptr_type := c.ts.with_refs(c.ts.tid_void(), 1)
	bool_type := c.ts.add_primitive(.bool)
	key_ref := c.addr_of_tmp(c.cast_if_needed(index.right, map_data.key_type), map_data.key_type, 'mget_k_', pos)
	key_ident := a.expr(a.expr(key_ref).data.prefix.right).data.ident
	key_ptr := c.key_ident_ref(key_ident, map_data.key_type, pos)
	map_left := index.left
	if !c.is_pure(map_left) {
		// the map is read up to four times below
		map_ptr := c.map_ref(map_left)
		map_ptr_tmp := c.make_tmp_decl('map_ref_', map_ptr, c.type_of(map_ptr), pos)
		map_left = c.make_prefix(.star, '*', map_ptr_tmp, c.type_of(map_left), pos)
	}
	value_ptr := c.make_tmp_decl('mget_r_', c.make_builtin_call('__map_get_check', c.make_args(c.map_ref(map_left), key_ref), pos), voidptr_type, pos)
	value_ptr_ident :: a.expr(value_ptr).data.ident
	// if missing, store the zero value and point at it
	zero_ident := c.tmp_name('mset_v_')
	missing := []ast.StmtId{cap: 3, @allocator: a.allocator}
	missing << c.make_decl(zero_ident, c.type_zero_value(value_type, pos), value_type, scope, pos)
	value_kind :: c.ts.kind_of(c.type_of_unaliased(value_type))
	if c.type_ref_count(value_type) == 0 && (value_kind == .array || value_kind == .map_type) {
		// a container made in a map uses the allocator of the map
		alloc_type := c.allocator_type()
		missing << c.make_assign_stmt(c.make_member(c.make_ident(zero_ident, scope, value_type, pos), 'allocator', scope, alloc_type, pos), c.make_member(map_left, 'allocator', scope, alloc_type, pos), pos)
	}
	zero_ref := c.make_prefix(.amp, '&', c.make_ident(zero_ident, scope, value_type, pos), c.type_of_ref(value_type), pos)
	missing << c.make_expr_stmt(c.make_builtin_call('__map_set', c.make_args(c.map_ref(map_left), key_ptr, zero_ref), pos), pos)
	again := c.make_builtin_call('__map_get_check', c.make_args(c.map_ref(map_left), c.key_ident_ref(key_ident, map_data.key_type, pos)), pos)
	missing << c.make_assign_stmt(c.make_ident(value_ptr_ident.value, value_ptr_ident.scope_id, voidptr_type, pos), again, pos)
	nil_expr := c.make_expr(ast.Expr{kind: .nil_lit, pos: pos}, c.ts.tid_nil())
	cond := c.make_infix(.eq, '==', c.make_ident(value_ptr_ident.value, value_ptr_ident.scope_id, voidptr_type, pos), nil_expr, bool_type, pos)
	c.fn_ctx.pre_stmts << c.make_if_stmt(cond, c.make_block(missing, scope, true, pos), ast.c_nothing, pos)
	val := c.make_prefix(.star, '*', c.make_cast(c.make_ident(value_ptr_ident.value, value_ptr_ident.scope_id, voidptr_type, pos), c.type_of_ref(value_type), pos), value_type, pos)
	a.set_expr(id, a.expr(val))
	c.set_type(id, value_type)
}

// key_ident_ref returns `&key` of key temporary `key_ident`.
fn (c &Cat) key_ident_ref(key_ident ast.IdentData, key_type types.TypeId, pos w.Pos) ast.ExprId {
	return c.make_prefix(.amp, '&', c.make_ident(key_ident.value, key_ident.scope_id, key_type, pos), c.type_of_ref(key_type), pos)
}

// is_pure returns `true` if expression `id` can be evaluated twice, like identifiers, fields, literals and
// arithmetic of those.
fn (c &Cat) is_pure(id ast.ExprId) bool {
	a := c.fn_ctx.unit.code_ast
	e :: a.expr(id)
	return match e.kind {
		.ident, .basic_lit, .context_expr { true }
		.member { c.is_pure(e.data.ident.left) }
		.group, .cast_expr { c.is_pure(e.data.group.left) }
		.infix { e.data.infix.operator.kind != .left_shift && c.is_pure(e.data.infix.left) && c.is_pure(e.data.infix.right) }
		.prefix { e.data.prefix.operator.kind != .amp && c.is_pure(e.data.prefix.right) }
		else { false }
	}
}

// simple_or_value returns value of `or { v }` block `or_block` if it is just a pure value, or `none`.
fn (c &Cat) simple_or_value(or_block ast.StmtId) ?ast.ExprId {
	a := c.fn_ctx.unit.code_ast
	st :: a.stmt(or_block)
	if st.kind != .block || st.data.block.body.len != 1 {
		return none
	}
	only_stmt :: a.stmt(st.data.block.body[0])
	if only_stmt.kind != .expr_stmt || !c.is_pure(only_stmt.data.es.expr) {
		return none
	}
	return only_stmt.data.es.expr
}

// rewrite_index_or_ternary replaces `a[i] or { v }` at `id` with `if i >= 0 && i < a.len { a[i] } else { v }`.
fn (c &Cat) rewrite_index_or_ternary(id ast.ExprId, e ast.Expr, kind types.TypeKind, fallback ast.ExprId) {
	a := c.fn_ctx.unit.code_ast
	index :: e.data.index
	pos := e.pos
	scope := c.cur_scope()
	int_type := c.ts.add_primitive(.int)
	bool_type := c.ts.add_primitive(.bool)
	elem_type := c.type_of(id)
	index_value := c.cast_if_needed(index.right, int_type)
	len_expr := c.make_member(index.left, w.c_array_len_field, scope, int_type, pos)
	if kind == .fixed_array {
		len_expr = c.make_int(c.ts.get(c.type_of_unaliased(c.ts.with_refs(c.type_of(index.left), 0))).data.fa.len, .int, pos)
	} else if kind != .array {
		len_expr = c.make_cast(len_expr, int_type, pos)
	}
	in_range := c.make_infix(.and, '&&', c.make_infix(.ge, '>=', index_value, c.make_int(0, .int, pos), bool_type, pos), c.make_infix(.lt, '<', index_value, len_expr, bool_type, pos), bool_type, pos)
	c.set_type(in_range, bool_type)
	elem := c.make_index(index.left, index.right, elem_type, pos)
	a.expr_ref(elem).data.index.is_checked = true
	c.rewrite_expr(fallback)
	body := c.make_block(c.make_stmts(c.make_expr_stmt(elem, pos)), scope, true, pos)
	other :: c.make_block(c.make_stmts(c.make_expr_stmt(c.cast_if_needed(fallback, elem_type), pos)), scope, true, pos)
	a.set_expr(id, ast.Expr{
		kind: .if_expr
		pos:  pos
		data: ast.ExprData{if: ast.IfExprData{is_expr: true, cond: in_range, body: body, else_id: other}}
	})
	c.set_type(id, elem_type)
}
