// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.dag
$import w.facts
$import w.target
$import w.types

$if @d.time_cat || @d.time_all {
	$import time
}

// error_type records a cat stage type error, once per message.
fn (c &Cat) error_type(code_ast &ast.Ast, msg string, error_config w.WErrorConfig) {
	for _, e in code_ast.errors {
		if e.text == msg {
			return
		}
	}
	code_ast.errors << w.make_error(.cat, msg, error_config)
}

fn pos_calc_type_decl_keyword(code_ast &ast.Ast, st ast.Stmt) w.Pos {
	kw_len := if st.kind == .struct_decl {
		if code_ast.struct_decl_data(st).is_union {
			int(w.c_keyword_union_ident.len)
		} else {
			int(w.c_keyword_struct_ident.len)
		}
	} else if st.kind == .enum_decl {
		int(w.c_keyword_enum_ident.len)
	} else if st.kind == .alias_decl {
		int(w.c_keyword_alias_ident.len)
	} else {
		int(st.pos.len)
	}
	return st.pos.with_len(kw_len)
}

// register_c_layout registers a manual C layout declared via `@[foreign: <lib>; size: <bytes>; align: <bytes>]`.
// These are used to hint W's VM about a type's "real" size, since currently W's VM can not get that size from C reliably.
fn (c &Cat) register_c_layout(code_ast &ast.Ast, st ast.Stmt) {
	pos := pos_calc_type_decl_keyword(code_ast, st)
	attrs := code_ast.struct_decl_data(st).attributes
	size_attr := attrs.get(w.c_attr_size) or {
		if attrs.has(w.c_attr_align) {
			c.error_type(code_ast, '`@[${w.c_attr_align}]` needs `@[${w.c_attr_size}]`, a C size can not be derived from alignment alone'@error,
				pos: pos
			)
		}
		return
	}
	if !attrs.has(w.c_attr_foreign) {
		c.error_type(code_ast, '`@[${w.c_attr_size}]` is only valid on a `@[${w.c_attr_foreign}]` struct or union'@error,
			pos: pos
		)
		return
	}
	size := c.attribute_byte_count(code_ast, size_attr, pos) or { return }
	align := 0
	if align_attr := attrs.get(w.c_attr_align) {
		align = c.attribute_byte_count(code_ast, align_attr, pos) or { return }
		if align & (align - 1) != 0 {
			c.error_type(code_ast, '`@[${w.c_attr_align}: ${align}]` is not a power of two'@error,
				pos: pos
			)
			return
		}
		if size % align != 0 {
			c.error_type(code_ast, '`@[${w.c_attr_size}: ${size}]` is not a multiple of `@[${w.c_attr_align}: ${align}]`'@error,
				pos: pos
			)
			return
		}
	}
	if mirror := c.declared_fields_size(code_ast.struct_decl_data(st).struct_fields, code_ast.struct_decl_data(st).is_union, code_ast.struct_decl_data(st).scope_id) {
		if mirror > size {
			kind := if code_ast.struct_decl_data(st).is_union { 'union' } else { 'struct' }
			c.error_type(code_ast, 'the declared fields of `${code_ast.struct_decl_data(st).ident}` need ${mirror} bytes, more than the `@[${w.c_attr_size}: ${size}]` of the C ${kind}'@error,
				pos: pos
			)
			return
		}
	}
	key := c.facts.intern('${code_ast.struct_decl_data(st).scope_id}.${code_ast.struct_decl_data(st).ident}'@(c.allocator))
	layout := target.CLayout{
		size:  size
		align: align
	}
	c.facts.foreign_layouts[key] = layout
	c.layout.foreign[key] = layout
}

// attribute_byte_count returns the positive integer literal value of `attribute`, or `none` if it is not one.
fn (c &Cat) attribute_byte_count(code_ast &ast.Ast, attribute ast.Attribute, pos w.Pos) ?int {
	if attribute.value != ast.c_nothing {
		value := code_ast.expr(attribute.value)
		if value.kind == .basic_lit && value.data.lit.lit_kind == .integer {
			digits := value.data.lit.value.replace('_', '', c.allocator)
			n := digits.int()
			c.allocator.free(digits.str)
			if n > 0 {
				return n
			}
		}
	}
	c.error_type(code_ast, '`@[${attribute.ident}]` takes a positive integer byte count, e.g. `@[${attribute.ident}: 24]`'@error,
		pos: pos
	)
	return none
}

// declared_fields_size returns the bytes the *declared* fields of a `@[foreign; size: X; align: Y]`, or `none`.
// NOTE: the host maps every field through `c_concrete_field_type` first; the port's
// `DataLayout.size_of` already answers for `[]T`/`#[K]V` with the builtin layout.
fn (c &Cat) declared_fields_size(fields []ast.StructField, is_union bool, scope_id string) ?int {
	layout := c.layout
	concrete := []types.TypeField{cap: fields.len, @allocator: c.types_reg.allocator}
	defer {
		concrete.free()
	}
	for _, f in fields {
		rt := c.facts.resolve_type(f.tid, scope_id, ptr: false, alias: true, nested: true)
		if c.types_reg.is_unknown(rt) {
			return none
		}
		rec := c.types_reg.get(rt)
		if rec.kind == .deferred || rec.kind == .tref || c.types_reg.has_deferred(rt) {
			return none
		}
		ct := c.c_concrete_field_type(rt, scope_id)
		crec := c.types_reg.get(ct)
		if crec.kind == .deferred || crec.kind == .tref || c.types_reg.has_deferred(ct) {
			return none
		}
		concrete << types.TypeField{
			ident: f.ident
			tid:   ct
		}
	}
	if is_union {
		max := 0
		for _, f in concrete {
			s := layout.size_of(c.types_reg, f.tid)
			if s > max {
				max = s
			}
		}
		return max
	}
	return layout.struct_size(c.types_reg, concrete)
}

// builtin_array_member_kind returns `.field`/`.method` if `name` is a builtin `array` member, `none` otherwise
fn (c &Cat) builtin_array_member_kind(name string, from_scope string) ?w.MemberKind {
	r := c.facts.find_object(w.c_builtin_array_ident, from_scope)
	if !r.found() {
		return none
	}
	obj := c.facts.object_at(r.si, r.oi)
	if obj.kind != .type_obj {
		return none
	}
	rec := c.types_reg.get(obj.tid)
	if rec.kind == .struct_type {
		for _, f in rec.data.st.fields {
			if f.ident == name {
				return w.MemberKind.field
			}
		}
	}
	method_scope_id := '${c.facts.scopes[r.si].name}.${w.c_builtin_array_ident}'@(c.allocator)
	defer {
		c.allocator.free(method_scope_id.str)
	}
	if c.facts.find_in_scope(name, method_scope_id).found() {
		return w.MemberKind.method
	}
	return none
}

// builtin_map_member_kind returns `.field`/`.method` if `name` is a builtin `map` member, `none` otherwise
fn (c &Cat) builtin_map_member_kind(name string, from_scope string) ?w.MemberKind {
	r := c.facts.find_object(w.c_builtin_map_ident, from_scope)
	if !r.found() {
		return none
	}
	obj := c.facts.object_at(r.si, r.oi)
	if obj.kind != .type_obj {
		return none
	}
	rec := c.types_reg.get(obj.tid)
	if rec.kind == .struct_type {
		for _, f in rec.data.st.fields {
			if f.ident == name {
				return w.MemberKind.field
			}
		}
	}
	method_scope_id := '${c.facts.scopes[r.si].name}.${w.c_builtin_map_ident}'@(c.allocator)
	defer {
		c.allocator.free(method_scope_id.str)
	}
	if c.facts.find_in_scope(name, method_scope_id).found() {
		return w.MemberKind.method
	}
	return none
}

// check_builtin_member_shadow reports a method whose receiver is a `[]T`/`#[K]V` and whose
// name a builtin `array`/`map` member already has. Returns `false` if it reported one.
// NOTE: User methods live at `<scope>.[]Type`/`<scope>.#[K]V`, the builtin `array`/`map`
// struct methods live at `<scope>.array`/`<scope>.map`.
fn (c &Cat) check_builtin_member_shadow(code_ast &ast.Ast, st ast.Stmt, scope_id string, receiver_base_ident string) bool {
	ident := st.data.decl.ident
	if receiver_base_ident.starts_with('[]') {
		if member_kind := c.builtin_array_member_kind(ident, scope_id) {
			detail := if ident == w.c_builtin_array_method_push {
				'is used internally for the `arr << val` operator'
			} else if ident == w.c_builtin_array_method_set {
				'is used internally for `arr[i] = val`'
			} else if ident == w.c_builtin_array_method_pop {
				'is used for resolving return types for the array element type'
			} else if ident == w.c_builtin_array_method_clone || ident == w.c_builtin_array_method_slice_view
				|| ident == w.c_builtin_array_method_slice_clone {
				"returns receiver's *own* array type (needs CAT support)"
			} else {
				''
			}

			// NOTE: W renders an enum value as `.field`/`.method`, the host prints the bare name
			kind_name := if member_kind == .field { 'field' } else { 'method' }
			c.error_type(code_ast, 'method "${ident}" on `${receiver_base_ident}` shadowing of builtin ${kind_name} `array.${ident}` is not allowed'@error,
				pos:     st.pos
				details: w.Details{
					text: '`array.${ident}` ${detail}'
				}
			)
			return false
		}
	}
	if receiver_base_ident.starts_with('#[') {
		if member_kind := c.builtin_map_member_kind(ident, scope_id) {
			kind_name := if member_kind == .field { 'field' } else { 'method' }
			c.error_type(code_ast, 'method "${ident}" on `${receiver_base_ident}` shadowing of builtin ${kind_name} `map.${ident}` is not allowed'@error,
				pos: st.pos
			)
			return false
		}
	}
	return true
}

fn (c &Cat) upsert_var(scope_id string, ident string, tid types.TypeId) ! {
	r := c.facts.find_in_scope(ident, scope_id)
	if r.found() {
		// keep the parser recorded `hints`/`foreign` on the update
		existing := c.facts.object_at(r.si, r.oi)
		if !c.facts.update(scope_id, facts.ObjectRec{
			kind:    .var_obj
			ident:   ident
			tid:     tid
			hints:   existing.hints
			foreign: existing.foreign
		}) {
			return error('error updating var "${ident}" in scope "${scope_id}"'@error)
		}
		return
	}
	if !c.facts.insert(scope_id, facts.ObjectRec{
		kind:  .var_obj
		ident: ident
		tid:   tid
	}) {
		return error('error inserting var "${ident}" to scope "${scope_id}"'@error)
	}
}

pub fn (c &Cat) resolve_types(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat resolve_types took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.kind} "${code_ast.scope_id}")')
		}
	}
	c.resolve_types_in(code_ast, code_ast.body, code_ast.scope_id)
	if code_ast.has_errors() {
		return
	}
	c.resolve_builtin_types(code_ast)
}

// resolve_types_in registers and resolves the declarations of `body`: the top-level types and
// fns first, then every statement.
// NOTE: port: the host's `resolve_types_in` is one walk, here `resolve_types_top_level` + `resolve_types_stmts`
fn (c &Cat) resolve_types_in(code_ast &ast.Ast, body []ast.StmtId, scope_id string) {
	c.resolve_types_top_level(code_ast, body)
	if code_ast.has_errors() {
		return
	}
	c.resolve_types_stmts(code_ast, body, scope_id)
}

fn (c &Cat) resolve_builtin_types(code_ast &ast.Ast) {
	c.setup_option_result_scopes(code_ast)
	c.inject_method_receivers(code_ast, code_ast.body)
	c.fill_union_or_struct_init_defaults(code_ast)
}

// inject_method_receivers injects the receiver of every method call in `body` as its first argument.
pub fn (c &Cat) inject_method_receivers(code_ast &ast.Ast, body []ast.StmtId) {
	// OPTIMIZE: the faster this method can go the better... it is called in many places...
	for _, stmt_id in body {
		stmt := code_ast.stmt(stmt_id)
		match stmt.kind {
			.decl {
				if stmt.data.decl.value == ast.c_nothing {
					continue
				}
				value := code_ast.expr(stmt.data.decl.value)
				if value.kind == .fn_expr {
					c.inject_method_receivers_in_block(code_ast, code_ast.fn_data(value).body)
					continue
				}
				c.inject_method_receivers_in_expr(code_ast, stmt.data.decl.value)
			}
			.block {
				c.inject_method_receivers(code_ast, stmt.data.block.body)
			}
			.expr_stmt {
				c.inject_method_receivers_in_expr(code_ast, stmt.data.es.expr)
			}
			.return_stmt {
				if stmt.data.es.expr != ast.c_nothing {
					c.inject_method_receivers_in_expr(code_ast, stmt.data.es.expr)
				}
			}
			.assert_stmt {
				c.inject_method_receivers_in_expr(code_ast, stmt.data.es.expr)
				c.inject_method_receivers_in_expr(code_ast, stmt.data.es.message)
			}
			.print_stmt {
				c.inject_method_receivers_in_expr(code_ast, stmt.data.print.expr)
			}
			.for_stmt {
				// NOTE: port: the port's `for` keeps its `init` statement and `prelude` on the loop
				if stmt.data.for.init != ast.c_nothing {
					single := []ast.StmtId{cap: 1, @allocator: code_ast.allocator}
					single << stmt.data.for.init
					c.inject_method_receivers(code_ast, single)
					single.free()
				}
				c.inject_method_receivers(code_ast, stmt.data.for.prelude)
				if stmt.data.for.cond != ast.c_nothing {
					c.inject_method_receivers_in_expr(code_ast, stmt.data.for.cond)
				}
				if stmt.data.for.incr != ast.c_nothing {
					c.inject_method_receivers_in_expr(code_ast, stmt.data.for.incr)
				}
				c.inject_method_receivers_in_block(code_ast, stmt.data.for.stmt_body)
			}
			.context_push, .defer_stmt {
				c.inject_method_receivers_in_block(code_ast, stmt.data.defer.stmt_body)
			}
			else {}
		}
	}
}

// inject_method_receivers_in_block runs `inject_method_receivers` over the block `stmt_id`.
fn (c &Cat) inject_method_receivers_in_block(code_ast &ast.Ast, stmt_id ast.StmtId) {
	if stmt_id == ast.c_nothing {
		return
	}
	inner := code_ast.stmt(stmt_id)
	if inner.kind == .block {
		c.inject_method_receivers(code_ast, inner.data.block.body)
	}
}

fn (c &Cat) inject_method_receivers_in_expr(code_ast &ast.Ast, expr_id ast.ExprId) {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	match expr.kind {
		.call {
			c.inject_method_receivers_in_expr(code_ast, expr.data.call.left)
			for _, arg_id in expr.data.call.exprs {
				c.inject_method_receivers_in_expr(code_ast, arg_id)
			}
			c.inject_method_receivers_in_block(code_ast, expr.data.call.or_block)
			if expr.data.call.is_args_rewritten {
				return
			}
			callee := code_ast.expr(expr.data.call.left)
			if callee.kind == .member {
				if expr.data.call.is_receiver_injected
					|| (expr.data.call.exprs.len > 0 && expr.data.call.exprs[0] == callee.data.ident.left) {
					// Idempotency. Skip if the receiver is already in args[0]
				} else if c.is_method_call(code_ast, expr.data.call.scope_id, callee) {
					new_args := []ast.ExprId{cap: expr.data.call.exprs.len + 1, @allocator: code_ast.allocator}
					new_args << callee.data.ident.left
					for _, a in expr.data.call.exprs {
						new_args << a
					}
					patched := expr
					patched.data.call.exprs = new_args
					patched.data.call.is_receiver_injected = true
					code_ast.set_expr(expr_id, patched)
				}
			}
			was_bound := c.bind_variadic_call(code_ast, expr_id)
			if c.desugar_trailing_struct_syntax(code_ast, expr_id) && was_bound {
				settled := code_ast.expr(expr_id)
				settled.data.call.is_args_rewritten = true
				code_ast.set_expr(expr_id, settled)
			}
		}
		.member {
			c.inject_method_receivers_in_expr(code_ast, expr.data.ident.left)
		}
		.index {
			c.inject_method_receivers_in_expr(code_ast, expr.data.index.left)
			c.inject_method_receivers_in_expr(code_ast, expr.data.index.right)
			c.inject_method_receivers_in_block(code_ast, expr.data.index.or_block)
		}
		.struct_init {
			for _, kv in expr.data.struct_ini.kvs {
				c.inject_method_receivers_in_expr(code_ast, kv.value)
			}
		}
		.infix, .assign {
			c.inject_method_receivers_in_expr(code_ast, expr.data.infix.left)
			c.inject_method_receivers_in_expr(code_ast, expr.data.infix.right)
		}
		.prefix {
			c.inject_method_receivers_in_expr(code_ast, expr.data.prefix.right)
		}
		.group, .cast_expr {
			c.inject_method_receivers_in_expr(code_ast, expr.data.group.left)
		}
		.string_inter {
			for _, e in code_ast.sinter_data(expr).exprs {
				c.inject_method_receivers_in_expr(code_ast, e)
			}
			if code_ast.sinter_data(expr).at_expr != ast.c_nothing {
				c.inject_method_receivers_in_expr(code_ast, code_ast.sinter_data(expr).at_expr)
			}
		}
		.array_init {
			for _, e in expr.data.array_ini.exprs {
				c.inject_method_receivers_in_expr(code_ast, e)
			}
			c.inject_method_receivers_in_expr(code_ast, expr.data.array_ini.init_id)
			c.inject_method_receivers_in_expr(code_ast, expr.data.array_ini.cap_id)
			c.inject_method_receivers_in_expr(code_ast, expr.data.array_ini.len_id)
			c.inject_method_receivers_in_expr(code_ast, expr.data.array_ini.alloc_id)
		}
		.map_init {
			for _, kv in expr.data.map_ini.kvs {
				c.inject_method_receivers_in_expr(code_ast, kv.key)
				c.inject_method_receivers_in_expr(code_ast, kv.value)
			}
			c.inject_method_receivers_in_expr(code_ast, expr.data.map_ini.alloc_id)
		}
		.if_expr {
			if expr.data.if.match_expr != ast.c_nothing {
				c.inject_method_receivers_in_expr(code_ast, expr.data.if.match_expr)
			}
			c.inject_method_receivers_in_expr(code_ast, expr.data.if.cond)
			c.inject_method_receivers_in_block(code_ast, expr.data.if.body)
			for _, ei in expr.data.if.elseif {
				c.inject_method_receivers(code_ast, ei.prelude)
				c.inject_method_receivers_in_expr(code_ast, ei.cond)
				c.inject_method_receivers_in_block(code_ast, ei.body)
			}
			c.inject_method_receivers_in_block(code_ast, expr.data.if.else_id)
		}
		.fn_expr {
			// NOTE: port: `f(fn () { ... })` is walked here, the host reaches it via `register_fn_literals_in_stmt`
			c.inject_method_receivers_in_block(code_ast, code_ast.fn_data(expr).body)
		}
		else {}
	}
}

// arg_fills_trailing_param returns `true` if `arg` is given for the trailing param of type `ptype`.
fn (c &Cat) arg_fills_trailing_param(code_ast &ast.Ast, arg ast.ExprId, ptype types.TypeId, key string) bool {
	if code_ast.expr(arg).kind == .struct_init {
		return true
	}
	at := c.infer.infer_type_from_expr(code_ast, key, arg) or { return false }
	return c.types_reg.bare_ident(c.types_reg.unwrap_alias(at)) == c.types_reg.bare_ident(c.types_reg.unwrap_alias(ptype))
}

// bind_variadic_call collects the "middle" arguments of a call to a function with a variadic param into a fixed-size array
// So signature `fn f(rest ...int)` call `f(a, b, c)` becomes `f([3]int{a, b, c})`
fn (c &Cat) bind_variadic_call(code_ast &ast.Ast, expr_id ast.ExprId) bool {
	call := code_ast.expr(expr_id)
	if call.kind != .call {
		return true
	}
	fn_type := c.resolve_call_fn_type(code_ast, call) or { return false }
	params := c.types_reg.get(fn_type).data.fnt.params
	vi := -1
	for i, p in params {
		if p.is_variadic {
			vi = i
			break
		}
	}
	if vi < 0 {
		return true
	}
	args := call.data.call.exprs
	leading := vi
	if args.len > leading {
		// Idempotency
		slot := code_ast.expr(args[leading])
		if slot.kind == .array_init && slot.data.array_ini.is_fixed {
			return true
		}
	}

	key := call.data.call.scope_id
	trailing := 0
	remaining := args.len - leading
	for pi := params.len - 1; pi > vi; pi-- {
		if remaining <= 0 {
			break
		}
		ptype := params[pi].tid
		if c.is_optional_trailing_param(code_ast, ptype, key)
			&& !c.arg_fills_trailing_param(code_ast, args[leading + remaining - 1], ptype, key) {
			continue // omitted optional param
		}
		trailing++
		remaining--
	}
	if args.len < leading + trailing {
		// Too few arguments, let checker handle it
		return true
	}
	vararg_count := args.len - leading - trailing
	vrec := c.types_reg.get(params[vi].tid)
	elem_type := if vrec.kind == .array {
		vrec.data.wrap.value_type
	} else if vrec.kind == .fixed_array {
		vrec.data.fa.value_type
	} else {
		params[vi].tid
	}
	middle := []ast.ExprId{cap: vararg_count, @allocator: code_ast.allocator}
	for i := leading; i < leading + vararg_count; i++ {
		middle << args[i]
	}
	arr_id := code_ast.make_expr(ast.Expr{
		kind: .array_init
		pos:  call.pos
		data: ast.ExprData{
			array_ini: ast.ArrayInitData{
				tid:      c.types_reg.add_fixed_array(elem_type, vararg_count, ast.c_nothing)
				init_id:  ast.c_nothing
				cap_id:   ast.c_nothing
				len_id:   ast.c_nothing
				alloc_id: ast.c_nothing
				is_fixed: true
				exprs:    middle
			}
		}
	})
	new_args := []ast.ExprId{cap: leading + 1 + trailing, @allocator: code_ast.allocator}
	for i := 0; i < leading; i++ {
		new_args << args[i]
	}
	new_args << arr_id
	for i := leading + vararg_count; i < args.len; i++ {
		new_args << args[i]
	}
	patched := call
	patched.data.call.exprs = new_args
	code_ast.set_expr(expr_id, patched)
	return true
}

// is_method_call returns `true` if `callee` resolves to a method (and not e.g. a fn value field).
fn (c &Cat) is_method_call(code_ast &ast.Ast, scope_id string, callee ast.Expr) bool {
	if code_ast.expr(callee.data.ident.left).kind == .context_expr {
		return true
	}
	c.infer.resolve_method_fn_type(code_ast, scope_id, callee) or { return false }
	return true
}

fn (c &Cat) desugar_trailing_struct_syntax(code_ast &ast.Ast, expr_id ast.ExprId) bool {
	call := code_ast.expr(expr_id)
	if call.kind != .call {
		return true
	}
	user_named := false
	if call.data.call.exprs.len > 0 {
		last := code_ast.expr(call.data.call.exprs[call.data.call.exprs.len - 1])
		if last.kind == .struct_init && last.data.struct_ini.value == w.c_deferred_struct_type_ident {
			user_named = true
		}
	}
	fn_type := c.resolve_call_fn_type(code_ast, call) or {
		if user_named {
			c.make_named_args_error(code_ast, call.pos, 'callee is not a resolvable function')
		}
		return false
	}
	params := c.types_reg.get(fn_type).data.fnt.params
	if params.len == 0 {
		if user_named {
			c.make_named_args_error(code_ast, call.pos, 'function takes no arguments')
		}
		return true
	}
	call_key := call.data.call.scope_id
	last_param_resolved := c.types_reg.default_type(c.facts.resolve_type(params[params.len - 1].tid, call_key, ptr: false, alias: true))
	lrec := c.types_reg.get(last_param_resolved)
	if lrec.kind != .struct_type || lrec.refs > 0 {
		if user_named && lrec.kind != .tref {
			c.make_named_args_error(code_ast, call.pos, 'the last parameter must be a `struct` (got `${c.types_reg.ident(last_param_resolved)}`)'@error)
		}
		return lrec.kind != .tref && lrec.kind != .deferred
	}
	struct_ident := lrec.data.st.ident
	type_scope_id := c.facts.scope_id_of(last_param_resolved, call_key)
	if type_scope_id == '' {
		if user_named {
			c.make_named_args_error(code_ast, call.pos, 'could not resolve struct `${struct_ident}`'@error)
		}
		return false
	}
	args_len := call.data.call.exprs.len
	if args_len + 1 == params.len {
		if user_named {
			c.error_type(code_ast, 'named argument(s) fill the trailing `struct`, but positional argument(s) before it are missing',
				pos: call.pos
			)
			return true
		}
		decl := c.find_struct_decl(code_ast, last_param_resolved) or {
			c.error_type(code_ast, 'expected ${params.len} argument, but got ${args_len}'@error,
				pos: call.pos
			)
			return true
		}
		if !decl.attributes.has(w.c_attr_params) {
			c.error_type(code_ast, 'expected ${params.len} argument, but got ${args_len}'@error,
				pos:     call.pos
				details: w.Details{
					text: 'Adding a `@[params]` attribute to `${struct_ident}` will allow the struct to be omitted (default struct values are then passed)'@error
				}
			)
			return true
		}
		deferred := code_ast.make_expr(ast.Expr{
			kind: .struct_init
			pos:  call.pos
			data: ast.ExprData{
				struct_ini: ast.StructInitData{
					value:           struct_ident
					origin_scope_id: c.facts.intern(type_scope_id.all_before_last('.', c.allocator))
					kvs:             []ast.KeyValue{@allocator: code_ast.allocator}
				}
			}
		})
		new_call := call
		new_args := call.data.call.exprs.clone(code_ast.allocator)
		new_args << deferred
		new_call.data.call.exprs = new_args
		code_ast.set_expr(expr_id, new_call)
		return true
	}
	if args_len == params.len {
		last_id := call.data.call.exprs[call.data.call.exprs.len - 1]
		last_arg := code_ast.expr(last_id)
		if last_arg.kind == .struct_init {
			if last_arg.data.struct_ini.value == w.c_deferred_struct_type_ident {
				patched := last_arg
				patched.data.struct_ini.value = struct_ident
				patched.data.struct_ini.origin_scope_id = c.facts.intern(type_scope_id.all_before_last('.', c.allocator))
				code_ast.set_expr(last_id, patched)
			}
		}
	}
	return true
}

fn (c &Cat) make_named_args_error(code_ast &ast.Ast, pos w.Pos, reason string) {
	c.error_type(code_ast, 'named arguments are not allowed here: ${reason}'@error,
		pos: pos
	)
}

// type_variant_name returns the host's `types.Type` variant name of a type declaration
// `kind` (`Struct`, `Union`, `Enum`, `Alias`), the redeclaration error vocabulary.
fn type_variant_name(kind types.TypeKind) string {
	if kind == .struct_type {
		return 'Struct'
	}
	if kind == .union_type {
		return 'Union'
	}
	if kind == .enum_type {
		return 'Enum'
	}
	if kind == .alias_type {
		return 'Alias'
	}
	return 'Type'
}

// upsert_type inserts the type declared by `st` as `ident` in `scope_id`, or checks an existing
// registration declares the same kind of type.
// NOTE: port: the record is built on insert, an interned record updates in place so an entry stays
fn (c &Cat) upsert_type(code_ast &ast.Ast, scope_id string, ident string, st ast.Stmt) ! {
	kind := if st.kind == .struct_decl {
		if code_ast.struct_decl_data(st).is_union {
			types.TypeKind.union_type
		} else {
			types.TypeKind.struct_type
		}
	} else if st.kind == .enum_decl {
		types.TypeKind.enum_type
	} else {
		types.TypeKind.alias_type
	}
	r := c.facts.find_in_scope(ident, scope_id)
	if r.found() {
		obj := c.facts.object_at(r.si, r.oi)
		if obj.kind != .type_obj {
			existing_kind := if obj.kind == .fn_obj { 'Fn' } else { 'Var' }
			return error('cannot upsert "${ident}" in scope "${scope_id}": existing entry is a ${existing_kind}, not a Type'@error)
		}
		if obj.tid <= 0 {
			return
		}
		existing := c.types_reg.kind_of(obj.tid)
		if existing != .struct_type && existing != .union_type && existing != .enum_type && existing != .alias_type {
			return
		}
		if existing != kind {
			return error('cannot redefine "${ident}" in scope "${scope_id}" as ${type_variant_name(kind)}; already registered as ${type_variant_name(existing)}'@error)
		}
		if existing == .struct_type || existing == .union_type {
			// the host updates the registration with the fields resolved so far
			c.resolve_struct_fields(obj.tid, scope_id)
		} else if existing == .alias_type {
			arec := c.types_reg.get(obj.tid)
			target := c.infer.resolve_type(arec.data.al.value_type, scope_id)
			if target != arec.data.al.value_type {
				upd := arec
				upd.data.al.value_type = target
				c.types_reg.set(obj.tid, upd)
			}
		}
		return
	}
	tid := match st.kind {
		.struct_decl { c.struct_decl_type(code_ast.struct_decl_data(st)) }
		.enum_decl { c.enum_decl_type(code_ast.enum_decl_data(st)) }
		else {
			c.types_reg.add(types.TypeRec{
				kind: .alias_type
				data: types.TypeData{
					al: types.AliasData{ident: ident, value_type: c.infer.resolve_type(st.data.alias_decl.target_tid, scope_id)}
				}
			})
		}
	}
	if !c.facts.insert(scope_id, facts.ObjectRec{kind: .type_obj, ident: ident, tid: tid}) {
		return error('error inserting type "${ident}" to scope "${scope_id}"'@error)
	}
}

// resolve_struct_fields resolves the field types of struct/union record `tid` in place.
// NOTE: port: the interned record is updated, the host re-registers the `types.Struct` value
fn (c &Cat) resolve_struct_fields(tid types.TypeId, scope_id string) {
	rec := c.types_reg.get(tid)
	changed := false
	fields := []types.TypeField{cap: rec.data.st.fields.len, @allocator: c.types_reg.allocator}
	for _, f in rec.data.st.fields {
		rf := f
		resolved := c.infer.resolve_type(f.tid, scope_id)
		if resolved != f.tid {
			rf.tid = resolved
			changed = true
		}
		fields << rf
	}
	if !changed {
		fields.free()
		return
	}
	upd := rec
	upd.data.st.fields = fields
	c.types_reg.set(tid, upd)
}

// set_struct_fields_from_decl sets the fields of struct/union record `tid` to the fields of its
// declaration `st`, resolved.
// NOTE: port: the interned record is updated, the host rebuilds and re-registers the `types.Struct`
fn (c &Cat) set_struct_fields_from_decl(tid types.TypeId, sd &ast.StructDeclData) {
	rec := c.types_reg.get(tid)
	if rec.kind != .struct_type && rec.kind != .union_type {
		return
	}
	fields := []types.TypeField{cap: sd.struct_fields.len, @allocator: c.types_reg.allocator}
	changed := rec.data.st.fields.len != sd.struct_fields.len
	for i, f in sd.struct_fields {
		ftid := c.infer.resolve_type(f.tid, sd.scope_id)
		if !changed {
			old := rec.data.st.fields[i]
			changed = old.ident != f.ident || old.tid != ftid || old.default_expr != f.default_id
		}
		fields << types.TypeField{
			ident:        f.ident
			tid:          ftid
			default_expr: f.default_id
		}
	}
	if !changed {
		fields.free()
		return
	}
	upd := rec
	upd.data.st.fields = fields
	c.types_reg.set(tid, upd)
}

// struct_decl_type interns the struct/union `TypeRec` declared by `st`.
fn (c &Cat) struct_decl_type(sd &ast.StructDeclData) types.TypeId {
	fields := sd.struct_fields
	tfields := []types.TypeField{cap: fields.len, @allocator: c.types_reg.allocator}
	for _, f in fields {
		tfields << types.TypeField{
			ident:        f.ident
			tid:          f.tid
			default_expr: f.default_id
		}
	}
	kind := if sd.is_union { types.TypeKind.union_type } else { types.TypeKind.struct_type }
	tid := c.types_reg.add(types.TypeRec{
		kind: kind
		data: types.TypeData{
			st: types.StructData{
				ident:      sd.ident
				scope_id:   sd.scope_id
				fields:     tfields
				is_foreign: sd.attributes.has(w.c_attr_foreign)
			}
		}
	})
	c.resolve_struct_fields(tid, sd.scope_id)
	return tid
}

// enum_decl_type interns the enum `TypeRec` declared by `st`.
// The fields are filled in once every type name of the body is registered
// (`resolve_types_top_level`, `eval_enum_field_int`).
fn (c &Cat) enum_decl_type(ed &ast.EnumDeclData) types.TypeId {
	return c.types_reg.add(types.TypeRec{
		kind: .enum_type
		data: types.TypeData{
			en: types.EnumData{
				ident:       ed.ident
				scope_id:    ed.scope_id
				enum_fields: []types.EnumField{@allocator: c.types_reg.allocator}
				as_prim:     ed.as_prim
			}
		}
	})
}

// eval_enum_field_int returns an `i64` for the enum-field value expression.
// eval_enum_field_int returns `none` if the expression can not be statically reduced.
fn (c &Cat) eval_enum_field_int(code_ast &ast.Ast, body []ast.StmtId, scope_id string, field_values #[string]i64, expr_id ast.ExprId) ?i64 {
	v := code_ast.expr(expr_id)
	match v.kind {
		.basic_lit {
			if v.data.lit.lit_kind == .integer {
				return v.data.lit.value.i64()
			}
		}
		.ident {
			if v.data.ident.value in field_values {
				return field_values[v.data.ident.value]
			}
			for _, sid in body {
				s := code_ast.stmt(sid)
				if s.kind == .decl && s.data.decl.ident == v.data.ident.value && s.data.decl.value != ast.c_nothing {
					return c.eval_enum_field_int(code_ast, body, scope_id, field_values, s.data.decl.value)
				}
			}
		}
		.member {
			if access := c.infer.resolve_enum_member_access(code_ast, v, scope_id) {
				for _, of in c.types_reg.get(access.enum_tid).data.en.enum_fields {
					if of.ident == v.data.ident.value {
						return of.value
					}
				}
				return none
			}
		}
		.enum_value {
			if v.data.ident.value in field_values {
				return field_values[v.data.ident.value]
			}
		}
		.infix {
			l := c.eval_enum_field_int(code_ast, body, scope_id, field_values, v.data.infix.left) or { return none }
			r := c.eval_enum_field_int(code_ast, body, scope_id, field_values, v.data.infix.right) or { return none }
			match v.data.infix.operator.kind {
				.plus { return l + r }
				.dash { return l - r }
				.star { return l * r }
				else {}
			}
		}
		.prefix {
			r := c.eval_enum_field_int(code_ast, body, scope_id, field_values, v.data.prefix.right) or { return none }
			match v.data.prefix.operator.kind {
				.dash { return -r }
				.bit_not { return ~r }
				else {}
			}
		}
		.group {
			return c.eval_enum_field_int(code_ast, body, scope_id, field_values, v.data.group.left)
		}
		else {}
	}
	return none
}

// register_ffi_lib_decl inserts a `Var` of type `FFILib` for `x :: $system_library 'libc'` / `$library './path.so'` declarations.
fn (c &Cat) register_ffi_lib_decl(code_ast &ast.Ast, st ast.Stmt, value_expr ast.Expr, ffi_user bool) ! {
	if c.facts.find_in_scope(st.data.decl.ident, st.data.decl.scope_id).found() {
		return
	}
	inner_expr := code_ast.expr(value_expr.data.ct.left)
	if inner_expr.kind != .basic_lit {
		name := if ffi_user { 'library' } else { 'system_library' }
		return error('expected string literal for `\$${name}` library path'@error)
	}
	tid := c.types_reg.add(types.TypeRec{
		kind: .ffi_lib
		data: types.TypeData{
			ffi: types.FFIData{
				ident:    inner_expr.data.lit.value
				ffi_user: ffi_user
			}
		}
	})
	if !c.facts.insert(st.data.decl.scope_id, facts.ObjectRec{kind: .var_obj, ident: st.data.decl.ident, tid: tid}) {
		return error('error inserting var "${st.data.decl.ident}" to scope "${st.data.decl.scope_id}"'@error)
	}
}

// check_alias_method_shadow returns `true` (and emits an AST error) when registering a method on `receiver_ident` that
// already exists. `has_shadow_attr` is `true` if the method has an `@[shadow]` attribute, which explicitly permits shadowing.
// Examples:
//  - receiver is an `alias` and the wrapped type already has the method.
//  - receiver is a concrete type and some `alias` to it already has the method.
fn (c &Cat) check_alias_method_shadow(code_ast &ast.Ast, st ast.Stmt, scope_id string, receiver_ident string, has_shadow_attr bool) bool {
	r := c.facts.find_object(receiver_ident, scope_id)
	if !r.found() || c.facts.object_at(r.si, r.oi).kind != .type_obj {
		return false
	}
	receiver_tid := c.facts.object_at(r.si, r.oi).tid
	if receiver_tid > 0 && c.types_reg.kind_of(receiver_tid) == .alias_type {
		unwrapped := c.facts.resolve_type(receiver_tid, scope_id, ptr: false, alias: true)
		wrapped_ident := c.types_reg.bare_ident(unwrapped)
		if wrapped_ident == '' {
			return false
		}
		wrapped_scope_id := c.facts.scope_id_of(unwrapped, scope_id)
		if wrapped_scope_id == '' {
			return false
		}
		if c.facts.find_in_scope(st.data.decl.ident, wrapped_scope_id).found() {
			if has_shadow_attr {
				c.mi_add_shadow_method(c.facts.intern('${c.facts.scopes[r.si].name}.${receiver_ident}.${st.data.decl.ident}'@(c.allocator)))
				return false
			}
			c.error_type(code_ast, 'method `${st.data.decl.ident}` on alias `${receiver_ident}` shadows method `${wrapped_ident}.${st.data.decl.ident}`. Shadowing is not allowed'@error,
				pos:     st.pos
				details: w.Details{
					text: 'mark the method `@[${w.c_attr_shadow}]` if the shadowing is intended'
				}
			)
			return true
		}
		if has_shadow_attr {
			c.error_type(code_ast, '`@[${w.c_attr_shadow}]` method `${st.data.decl.ident}` on alias `${receiver_ident}` shadows no `${wrapped_ident}.${st.data.decl.ident}` method'@error,
				pos: st.pos
			)
			return true
		}
		return false
	}
	if has_shadow_attr {
		c.error_type(code_ast, '`@[${w.c_attr_shadow}]` is only allowed on `alias` methods, `${receiver_ident}` is not an alias'@error,
			pos: st.pos
		)
		return true
	}
	for si := 0; si < c.facts.scopes.len; si++ {
		// types are declared at the top level only (`global`, `global.main`, `global.<module>`)
		parent := c.facts.scopes[si].parent
		if parent >= 0 && c.facts.scopes[parent].parent >= 0 {
			continue
		}
		for oi := 0; oi < c.facts.scopes[si].objects.len; oi++ {
			obj := &c.facts.scopes[si].objects[oi]
			if obj.kind != .type_obj || obj.tid <= 0 {
				continue
			}
			obj_tid := obj.tid
			if c.types_reg.kind_of(obj_tid) != .alias_type {
				continue
			}
			scope_name := c.facts.scopes[si].name
			alias_ident := c.types_reg.get(obj_tid).data.al.ident
			unwrapped := c.facts.resolve_type(obj_tid, scope_name, ptr: false, alias: true)
			if c.types_reg.bare_ident(unwrapped) != receiver_ident {
				continue
			}
			alias_method_scope_id := '${scope_name}.${alias_ident}'
			shadow_key := '${alias_method_scope_id}.${st.data.decl.ident}'
			shadowed := shadow_key in c.decls.shadow_methods
			context.@allocator.free(shadow_key.str)
			if shadowed {
				context.@allocator.free(alias_method_scope_id.str)
				continue
			}
			found := c.facts.find_in_scope(st.data.decl.ident, alias_method_scope_id).found()
			context.@allocator.free(alias_method_scope_id.str)
			if found {
				c.error_type(code_ast, 'method `${st.data.decl.ident}` on alias `${alias_ident}` shadows method `${receiver_ident}.${st.data.decl.ident}`. Shadowing is not allowed'@error,
					pos:     st.pos
					details: w.Details{
						text: 'mark the `${alias_ident}.${st.data.decl.ident}` method `@[${w.c_attr_shadow}]` if the shadowing is intended'@error
					}
				)
				return true
			}
		}
	}
	return false
}

// check_op_method checks signatures and duplicate operator ("overload") methods (for `==`, `!=`, `<`, `<=`, `>`, `>=`).
fn (c &Cat) check_op_method(code_ast &ast.Ast, st ast.Stmt, fe ast.Expr, target_scope_id string, receiver_base_ident string) bool {
	ident := st.data.decl.ident
	op_key := c.facts.intern('${target_scope_id}.${ident}'@(c.allocator))
	if op_key in c.decls.op_method_decls {
		first_pos := c.decls.op_method_decls[op_key]
		if first_pos != st.pos {
			c.error_type(code_ast, 'duplicate operator method `${ident}` for `${receiver_base_ident}`'@error,
				pos:     st.pos
				details: w.Details{
					text: 'value and reference receivers share one method entry, declare only one `${ident}` per type'
				}
			)
			return false
		}
	} else {
		c.mi_add_op_method_decl(op_key, st.pos)
	}
	receiver_tid := code_ast.fn_data(fe).params[0].tid
	sig_ok := code_ast.fn_data(fe).params.len == 2 && c.types_reg.refs(receiver_tid) == 1
	if sig_ok {
		param_tid := code_ast.fn_data(fe).params[1].tid
		sig_ok = c.types_reg.refs(param_tid) == 1 && c.types_reg.bare_ident(param_tid) == c.types_reg.bare_ident(receiver_tid)
	}
	if sig_ok {
		sig_ok = false
		rt := code_ast.fn_data(fe).return_tid
		if rt > 0 {
			rec := c.types_reg.get(rt)
			sig_ok = rec.refs == 0 && rec.kind == .primitive && rec.data.prim.prim == .bool
		}
	}
	if !sig_ok {
		c.error_type(code_ast, 'operator method `${ident}` must be declared as `fn (a &${receiver_base_ident}) ${ident} (b &${receiver_base_ident}) bool`'@error,
			pos: st.pos
		)
		return false
	}
	return true
}

// collect_local_var_deps collects dependencies (`deps`) of `IdentExpr`s found in `locals`.
// TODO: maybe move all of the collects for sort_top_level_orders here? So it is not done multiple times?
fn (c &Cat) collect_local_var_deps(code_ast &ast.Ast, expr_id ast.ExprId, locals #[string]bool, deps []string) {
	if expr_id == ast.c_nothing {
		return
	}
	e := code_ast.expr(expr_id)
	if e.kind == .ident {
		if e.data.ident.value in locals && e.data.ident.value !in deps {
			deps << e.data.ident.value
		}
		return
	}
	if e.kind == .call {
		c.collect_local_var_deps(code_ast, e.data.call.left, locals, deps)
		for _, arg in e.data.call.exprs {
			c.collect_local_var_deps(code_ast, arg, locals, deps)
		}
		return
	}
	if e.kind == .member {
		c.collect_local_var_deps(code_ast, e.data.ident.left, locals, deps)
		return
	}
	if e.kind == .infix || e.kind == .assign {
		c.collect_local_var_deps(code_ast, e.data.infix.left, locals, deps)
		c.collect_local_var_deps(code_ast, e.data.infix.right, locals, deps)
		return
	}
	if e.kind == .prefix {
		c.collect_local_var_deps(code_ast, e.data.prefix.right, locals, deps)
		return
	}
	if e.kind == .group || e.kind == .cast_expr {
		c.collect_local_var_deps(code_ast, e.data.group.left, locals, deps)
		return
	}
	if e.kind == .index {
		c.collect_local_var_deps(code_ast, e.data.index.left, locals, deps)
		c.collect_local_var_deps(code_ast, e.data.index.right, locals, deps)
		return
	}
	if e.kind == .struct_init {
		for _, kv in e.data.struct_ini.kvs {
			c.collect_local_var_deps(code_ast, kv.value, locals, deps)
		}
		return
	}
	if e.kind == .array_init {
		for _, x in e.data.array_ini.exprs {
			c.collect_local_var_deps(code_ast, x, locals, deps)
		}
		return
	}
	if e.kind == .comptime_expr {
		c.collect_local_var_deps(code_ast, e.data.ct.left, locals, deps)
		return
	}
}

// resolve_types_top_level registers and checks the top level declarations of `body`: a type
// redeclared as a different variant errors and cyclic value
// dependencies error.
fn (c &Cat) resolve_types_top_level(code_ast &ast.Ast, body []ast.StmtId) {
	local_var_idents := #[string]bool{@allocator: c.allocator}
	for _, sid in body {
		st := code_ast.stmt(sid)
		if st.kind == .decl && st.data.decl.value != ast.c_nothing {
			ve := code_ast.expr(st.data.decl.value)
			if ve.kind == .comptime_expr {
				if ve.data.ct.ct_ident == .system_library {
					c.register_ffi_lib_decl(code_ast, st, ve, false) or {
						c.error_type(code_ast, err.msg(), pos: st.pos)
					}
				} else if ve.data.ct.ct_ident == .library {
					c.register_ffi_lib_decl(code_ast, st, ve, true) or {
						c.error_type(code_ast, err.msg(), pos: st.pos)
					}
				}
			}
			if ve.kind != .fn_expr {
				local_var_idents[st.data.decl.ident] = true
			} else if !c.fn_expr_is_poly_template(code_ast.fn_data(ve)) {
				c.register_fn_expr(code_ast, st, ve) or {
					c.error_type(code_ast, err.msg(), pos: st.pos)
				}
			}
		} else if st.kind == .struct_decl {
			c.register_c_layout(code_ast, st)
			if code_ast.struct_decl_data(st).poly_params.len == 0 {
				c.upsert_type(code_ast, code_ast.struct_decl_data(st).scope_id, code_ast.struct_decl_data(st).ident, st) or {
					c.error_type(code_ast, err.msg(), pos: pos_calc_type_decl_keyword(code_ast, st))
					continue
				}
			}
		} else if st.kind == .enum_decl {
			if code_ast.enum_decl_data(st).poly_params.len == 0 {
				c.upsert_type(code_ast, code_ast.enum_decl_data(st).scope_id, code_ast.enum_decl_data(st).ident, st) or {
					c.error_type(code_ast, err.msg(), pos: pos_calc_type_decl_keyword(code_ast, st))
					continue
				}
			}
		} else if st.kind == .alias_decl {
			c.upsert_type(code_ast, st.data.alias_decl.scope_id, st.data.alias_decl.ident, st) or {
				c.error_type(code_ast, err.msg(), pos: pos_calc_type_decl_keyword(code_ast, st))
				continue
			}

			// Error on `alias B = A` where `A` is itself an alias. Not allowed in W
			peeked := c.facts.resolve_type(st.data.alias_decl.target_tid, st.data.alias_decl.scope_id, ptr: false)
			if c.types_reg.kind_of(peeked) == .alias_type {
				peeked_ident := c.types_reg.get(peeked).data.al.ident
				c.error_type(code_ast, 'alias `${st.data.alias_decl.ident}` is an alias for `${peeked_ident}`. Aliases of aliases is not allowed'@error,
					pos:     st.pos
					details: w.Details{
						text: 'aliases are max one level in W. Use the aliased type `${peeked_ident}` directly instead'
					}
				)
			}
			target := st.data.alias_decl.target_tid
			if c.types_reg.kind_of(target) == .array && c.types_reg.is_ref(target) {
				c.error_type(code_ast, 'alias `${st.data.alias_decl.ident}` cannot be `&[]Type`. Arrays are always references, use `[]Type` instead'@error,
					pos: st.pos
				)
			}
		}
	}
	if code_ast.has_errors() {
		return
	}
	// Top-level is done: the fields resolve against every type name of the body
	for _, sid in body {
		st := code_ast.stmt(sid)
		if st.kind != .struct_decl || code_ast.struct_decl_data(st).poly_params.len > 0 {
			continue
		}
		r := c.facts.find_in_scope(code_ast.struct_decl_data(st).ident, code_ast.struct_decl_data(st).scope_id)
		if r.found() {
			obj := c.facts.object_at(r.si, r.oi)
			if obj.kind == .type_obj && obj.tid > 0 {
				c.set_struct_fields_from_decl(obj.tid, code_ast.struct_decl_data(st))
			}
		}
	}
	for _, sid in body {
		st := code_ast.stmt(sid)
		if st.kind != .enum_decl || code_ast.enum_decl_data(st).poly_params.len > 0 {
			continue
		}
		r := c.facts.find_in_scope(code_ast.enum_decl_data(st).ident, code_ast.enum_decl_data(st).scope_id)
		if !r.found() {
			continue
		}
		obj := c.facts.object_at(r.si, r.oi)
		if obj.kind != .type_obj || obj.tid <= 0 || c.types_reg.kind_of(obj.tid) != .enum_type {
			continue
		}
		fields := []types.EnumField{cap: code_ast.enum_decl_data(st).enum_fields.len, @allocator: c.types_reg.allocator}
		running := i64(0)
		field_values := #[string]i64{@allocator: c.allocator}
		for _, f in code_ast.enum_decl_data(st).enum_fields {
			if f.value_id != ast.c_nothing {
				if rv := c.eval_enum_field_int(code_ast, body, code_ast.enum_decl_data(st).scope_id, field_values, f.value_id) {
					running = rv
				}
			}
			field_values[f.ident] = running
			fields << types.EnumField{
				ident: f.ident
				value: running
			}
			running++
		}
		field_values.free()
		upd := c.types_reg.get(obj.tid)
		upd.data.en.enum_fields = fields
		c.types_reg.set(obj.tid, upd)
	}
	// Struct/union infinite cycles (e.g. `struct A { b B }; struct B { a A }`)
	// NOTE: the nodes are the types' `<scope_id>.<ident>`, a field with same named as type from another module (e.g. `struct Config { c vm.Config }` is not a cycle)
	struct_dag := dag.make(c.allocator)
	struct_decl_by_fqi := #[string]ast.StmtId{@allocator: c.allocator}
	defer {
		struct_dag.free()
		for k, _ in struct_decl_by_fqi {
			c.allocator.free(k.str)
		}
		struct_decl_by_fqi.free()
	}
	for _, sid in body {
		st := code_ast.stmt(sid)
		if st.kind != .struct_decl {
			continue
		}
		deps := []string{@allocator: c.allocator}
		node := '${code_ast.struct_decl_data(st).scope_id}.${code_ast.struct_decl_data(st).ident}'@(c.allocator)
		t := c.facts.find_type(code_ast.struct_decl_data(st).ident, code_ast.struct_decl_data(st).scope_id)
		trec := if t > 0 { c.types_reg.get(t) } else { types.TypeRec{} }
		if trec.kind == .struct_type || trec.kind == .union_type {
			for _, f in trec.data.st.fields {
				ft := c.types_reg.unwrap_alias(f.tid)
				if c.types_reg.is_ref(ft) {
					continue
				}
				rec := c.types_reg.get(ft)
				if rec.kind == .tref || rec.kind == .deferred {
					// a named field type is keyed by the scope it is declared in
					resolved := c.facts.resolve_type(ft, code_ast.struct_decl_data(st).scope_id, ptr: false, alias: true)
					if resolved > 0 && !c.types_reg.is_ref(resolved) {
						rec = c.types_reg.get(resolved)
					}
				}
				nested := if rec.kind == .struct_type || rec.kind == .union_type {
					'${rec.data.st.scope_id}.${rec.data.st.ident}'@(c.allocator)
				} else if rec.kind == .tref || rec.kind == .deferred {
					'${rec.data.named.scope_id}.${rec.data.named.ident}'@(c.allocator)
				} else {
					''
				}
				if nested != '' {
					if nested in deps {
						c.allocator.free(nested.str)
					} else {
						deps << nested
					}
				}
			}
		}
		struct_dag.add_once(node, deps)
		for _, d in deps {
			c.allocator.free(d.str)
		}
		deps.free()
		if node in struct_decl_by_fqi {
			c.allocator.free(node.str)
		}
		struct_decl_by_fqi[node] = sid
	}
	_ = struct_dag.resolve() or {
		node_fqi := err.msg().all_after_last(': ', c.allocator)
		if node_fqi in struct_decl_by_fqi {
			dup := code_ast.stmt(struct_decl_by_fqi[node_fqi])
			node := code_ast.struct_decl_data(dup).ident
			keyword := if code_ast.struct_decl_data(dup).is_union {
				w.c_keyword_union_ident
			} else {
				w.c_keyword_struct_ident
			}
			c.error_type(code_ast, 'invalid recursive struct `${node}`'@error,
				pos:     dup.pos.with_len(int(keyword.len))
				details: w.Details{
					text: 'Use `&${node}` as an alternative'
				}
			)
		}
		c.allocator.free(node_fqi.str)
	}
	local_solver := dag.make(c.allocator)
	by_ident := #[string]ast.StmtId{@allocator: c.allocator}
	defer {
		local_solver.free()
		by_ident.free()
		local_var_idents.free()
	}
	num_vars := 0
	scope_id := w.c_global_ident
	for _, sid in body {
		st := code_ast.stmt(sid)
		if st.kind != .decl || st.data.decl.value == ast.c_nothing {
			continue
		}
		ve := code_ast.expr(st.data.decl.value)
		if ve.kind == .fn_expr {
			continue
		}
		deps := []string{@allocator: c.allocator}
		c.collect_local_var_deps(code_ast, st.data.decl.value, local_var_idents, deps)
		local_solver.add_once(st.data.decl.ident, deps)
		deps.free()
		by_ident[st.data.decl.ident] = sid
		num_vars = num_vars + 1
		scope_id = st.data.decl.scope_id
	}
	if num_vars > 0 {
		ordered := local_solver.resolve() or {
			node := err.msg().all_after_last(': ', c.allocator)
			pos := w.Pos{}
			if node in by_ident {
				pos = code_ast.stmt(by_ident[node]).pos
			}
			c.allocator.free(node.str)
			c.error_type(code_ast, '(${@code.file}:${@code.line}) circular dependency in "${scope_id}" is not allowed'@error,
				pos: pos
			)
			return
		}
		for _, ident in ordered {
			if ident !in by_ident {
				continue
			}
			sid := by_ident[ident]
			st := code_ast.stmt(sid)
			value := code_ast.expr(st.data.decl.value)
			// `x :: $if ... { ... } $else { ... }`
			if value.kind == .comptime_expr && value.data.ct.ct_ident == .if {
				if_inner := code_ast.expr(value.data.ct.left)
				if if_inner.kind == .if_expr {
					c.resolve_types_if(code_ast, if_inner, st.data.decl.scope_id)
				}
			}
			// `x :: if ... { ... } else { ... }`
			if value.kind == .if_expr {
				c.resolve_types_if(code_ast, value, st.data.decl.scope_id)
			}
			c.refresh_deferred_var(st)
			c.register_decl_var(code_ast, st) or {
				c.error_type(code_ast, err.msg(), pos: st.pos)
			}
		}
	}
}

fn (c &Cat) check_variadic_readonly(code_ast &ast.Ast) {
	scopes := []string{@allocator: c.allocator}
	names := []string{@allocator: c.allocator}
	defer {
		scopes.free()
		names.free()
	}
	for i := 1; i < code_ast.exprs.len; i++ {
		e := code_ast.exprs[i]
		if e.kind == .fn_expr {
			for _, p in code_ast.fn_data(e).params {
				if p.is_variadic {
					// NOTE: the host's `FnExpr.scope_id()` is the fn's *own* scope; the port
					// keeps the declaring scope on the node and composes it (`checker.w`)
					scopes << ast.fn_scope_id(c.types_reg, code_ast.fn_data(e))
					names << p.ident
				}
			}
		}
	}
	if names.len == 0 {
		return
	}
	for i := 1; i < code_ast.exprs.len; i++ {
		e := code_ast.exprs[i]
		if e.kind == .infix {
			if e.data.infix.operator.kind == .left_shift {
				left := code_ast.expr(e.data.infix.left)
				if left.kind == .ident && c.ident_is_variadic(left, scopes, names) {
					c.error_type(code_ast, 'cannot `<<` (push) to variadic parameter `${left.data.ident.value}`, variadics are immutable'@error,
						pos: e.pos
					)
				}
			}
		} else if e.kind == .call {
			callee := code_ast.expr(e.data.call.left)
			if callee.kind == .member && callee.data.ident.value in ['push', 'pop', 'insert', 'delete'] {
				recv := code_ast.expr(callee.data.ident.left)
				if recv.kind == .ident && c.ident_is_variadic(recv, scopes, names) {
					c.error_type(code_ast, 'cannot call `${callee.data.ident.value}()` on variadic parameter `${recv.data.ident.value}`, variadics are immutable'@error,
						pos: e.pos
					)
				}
			}
		} else if e.kind == .assign {
			left := code_ast.expr(e.data.infix.left)
			if left.kind == .index {
				base := code_ast.expr(left.data.index.left)
				if base.kind == .ident && c.ident_is_variadic(base, scopes, names) {
					c.error_type(code_ast, 'cannot assign to an element of variadic parameter `${base.data.ident.value}`, variadics are immutable'@error,
						pos: e.pos
					)
				}
			}
		}
	}
}

fn (c &Cat) check_module_const_readonly(mk string) {
	if mk in c.const_checked_modules {
		return
	}
	c.const_checked_modules[mk] = true
	c.check_const_readonly(c.module_ast(mk), c.const_errors)
}

// check_const_readonly checks that constants are not mutated.
fn (c &Cat) check_const_readonly(code_ast &ast.Ast, errors []w.WError) {
	for i := 1; i < code_ast.exprs.len; i++ {
		e := code_ast.exprs[i]
		modified := ast.ExprId(ast.c_nothing)
		if e.kind == .assign {
			left := code_ast.expr(e.data.infix.left)
			if left.kind == .index || left.kind == .member {
				modified = e.data.infix.left
			} else if left.kind == .ident {
				if ident := c.const_root(code_ast, e.data.infix.left) {
					errors << w.make_error(.cat, 'cannot assign to constant `${ident}` (declared with `::`)',
						pos: e.pos
					)
				}
			}
		} else if e.kind == .infix {
			if e.data.infix.operator.kind == .left_shift && c.is_array_or_map_expr(code_ast, e.data.infix.left) {
				modified = e.data.infix.left
			}
		} else if e.kind == .call {
			callee := code_ast.expr(e.data.call.left)
			if callee.kind == .member && callee.data.ident.value in w.c_const_mutating_methods
				&& c.is_array_or_map_expr(code_ast, callee.data.ident.left) {
				modified = callee.data.ident.left
			}
		}
		if modified == ast.c_nothing {
			continue
		}
		if ident := c.const_root(code_ast, modified) {
			if ident.starts_with(c_tmp_comptime_for_view_prefix) {
				errors << w.make_error(.cat, 'cannot modify `attributes` in `\$for`, it is read-only',
					pos: e.pos
				)
				continue
			}
			errors << w.make_error(.cat, 'cannot modify constant `${ident}` (declared with `::`)',
				pos: e.pos
			)
		}
	}
}

// is_array_or_map_expr returns `true` if `id` is an `array` or `map` value.
fn (c &Cat) is_array_or_map_expr(code_ast &ast.Ast, id ast.ExprId) bool {
	scope_id := c.expr_scope_id(code_ast, id) or { return false }
	t := c.infer.infer_type_from_expr(code_ast, scope_id, id) or { return false }
	resolved := c.facts.resolve_type(t, scope_id, alias: true)
	if c.types_reg.get(resolved).refs > 0 {
		return false
	}
	kind := c.types_reg.kind_of(c.types_reg.unwrap_alias(resolved))
	return kind == .array || kind == .map_type
}

// const_root returns the `string` name of the `::` "root" constant that `id` is part of, if in a chain.
fn (c &Cat) const_root(code_ast &ast.Ast, id ast.ExprId) ?string {
	e := code_ast.expr(id)
	if e.kind == .ident {
		if c.is_const_var(code_ast, e.data.ident.value, e.data.ident.scope_id) {
			return e.data.ident.value
		}
	} else if e.kind == .index {
		return c.const_root(code_ast, e.data.index.left)
	} else if e.kind == .member {
		left := code_ast.expr(e.data.ident.left)
		if left.kind == .ident {
			mk := c.module_body_index(left.data.ident.value, e.data.ident.scope_id)
			if mk != '' {
				module_scope_id := c.facts.modules[mk].code_ast.scope_id
				r := c.facts.find_object(e.data.ident.value, module_scope_id)
				if r.found() && c.facts.scopes[r.si].name == module_scope_id
					&& c.is_const_var(code_ast, e.data.ident.value, module_scope_id) {
					return '${left.data.ident.value}.${e.data.ident.value}'@(c.allocator)
				}
				return none
			}
		}
		return c.const_root(code_ast, e.data.ident.left)
	}
	return none
}

// ident_is_variadic returns `true` when `id` is a variadic parameter (declared in enclosing scope).
fn (c &Cat) ident_is_variadic(id ast.Expr, scopes []string, names []string) bool {
	for i := 0; i < names.len; i++ {
		if id.data.ident.value == names[i] {
			if id.data.ident.scope_id == scopes[i] {
				return true
			}
			nested := '${scopes[i]}.'@(c.allocator)
			is_nested := id.data.ident.scope_id.starts_with(nested)
			c.allocator.free(nested.str)
			if is_nested {
				return true
			}
		}
	}
	return false
}

fn (c &Cat) resolve_types_stmts(code_ast &ast.Ast, body []ast.StmtId, scope_id string) {
	for _, sid in body {
		c.resolve_types_stmt(code_ast, sid, scope_id)
	}
}

fn (c &Cat) resolve_types_stmt(code_ast &ast.Ast, sid ast.StmtId, scope_id string) {
	c.register_fn_literals_in_stmt(code_ast, sid, scope_id)
	st := code_ast.stmt(sid)
	if st.kind == .decl {
		if st.data.decl.value == ast.c_nothing {
			if st.data.decl.foreign_lib != '' {
				c.register_decl_var(code_ast, st) or {
					c.error_type(code_ast, err.msg(), pos: st.pos)
				}
			}
			return
		}
		ve := code_ast.expr(st.data.decl.value)
		if ve.kind == .fn_expr {
			if !c.fn_expr_is_poly_template(code_ast.fn_data(ve)) {
				c.register_fn_expr(code_ast, st, ve) or {
					c.error_type(code_ast, err.msg(), pos: st.pos)
				}
			}
			c.resolve_types_fn(code_ast, ve)
			return
		}
		// `x :: $if ... { ... } $else { ... }`
		if ve.kind == .comptime_expr && ve.data.ct.ct_ident == .if {
			inner := code_ast.expr(ve.data.ct.left)
			if inner.kind == .if_expr {
				c.resolve_types_if(code_ast, inner, st.data.decl.scope_id)
			}
		}
		c.resolve_types_in_or_blocks(code_ast, st.data.decl.value, st.data.decl.scope_id)
		c.refresh_deferred_var(st)
		c.register_decl_var(code_ast, st) or {
			c.error_type(code_ast, err.msg(), pos: st.pos)
		}
		return
	}
	if st.kind == .block {
		inner_scope := if st.data.block.is_scoped { st.data.block.scope_id } else { scope_id }
		c.resolve_types_stmts(code_ast, st.data.block.body, inner_scope)
		return
	}
	if st.kind == .for_stmt {
		if st.data.for.init != ast.c_nothing {
			c.resolve_types_stmt(code_ast, st.data.for.init, scope_id)
		}
		c.resolve_types_for_in_vars(code_ast, st, scope_id)
		c.resolve_types_in_or_blocks(code_ast, st.data.for.cond, scope_id)
		c.resolve_types_in_or_blocks(code_ast, st.data.for.incr, scope_id)
		c.resolve_types_block(code_ast, st.data.for.stmt_body, scope_id)
		return
	}
	if st.kind == .expr_stmt {
		c.resolve_types_in_or_blocks(code_ast, st.data.es.expr, scope_id)
		return
	}
	if st.kind == .return_stmt {
		c.resolve_types_in_or_blocks(code_ast, st.data.es.expr, scope_id)
		return
	}
	if st.kind == .print_stmt {
		c.resolve_types_in_or_blocks(code_ast, st.data.print.expr, scope_id)
		return
	}
	if st.kind == .assert_stmt {
		c.resolve_types_in_or_blocks(code_ast, st.data.es.expr, scope_id)
		c.resolve_types_in_or_blocks(code_ast, st.data.es.message, scope_id)
		return
	}
	if st.kind == .defer_stmt || st.kind == .context_push {
		c.resolve_types_block(code_ast, st.data.defer.stmt_body, scope_id)
		return
	}
}

// resolve_types_for_in_vars records the inferred element/key types of a for-in loop's
// variables on their facts objects (the parser registers them untyped, the iterable
// decides - like the host's resolve over `ForStmt`).
fn (c &Cat) resolve_types_for_in_vars(code_ast &ast.Ast, st ast.Stmt, scope_id string) {
	if st.data.for.ident == '' {
		return
	}
	body := code_ast.stmt(st.data.for.stmt_body)
	var_scope := if body.kind == .block && body.data.block.scope_id != '' {
		body.data.block.scope_id
	} else {
		scope_id
	}
	if st.data.for.style == .for_in_range {
		c.upsert_var(var_scope, st.data.for.ident, c.types_reg.add_primitive(.int)) or {}
		return
	}
	if st.data.for.style != .for_in_array {
		return
	}
	it := c.infer.infer_type_from_expr(code_ast, scope_id, st.data.for.cond) or { return }
	resolved := c.facts.resolve_type(it, scope_id, alias: true)
	rec := c.types_reg.get(resolved)
	if rec.kind == .array {
		c.upsert_var(var_scope, st.data.for.ident, rec.data.wrap.value_type) or {}
		if st.data.for.key_ident != '' {
			c.upsert_var(var_scope, st.data.for.key_ident, c.types_reg.add_primitive(.int)) or {}
		}
		return
	}
	if rec.kind == .fixed_array {
		c.upsert_var(var_scope, st.data.for.ident, rec.data.fa.value_type) or {}
		if st.data.for.key_ident != '' {
			c.upsert_var(var_scope, st.data.for.key_ident, c.types_reg.add_primitive(.int)) or {}
		}
		return
	}
	if rec.kind == .map_type {
		c.upsert_var(var_scope, st.data.for.ident, rec.data.mp.value_type) or {}
		if st.data.for.key_ident != '' {
			c.upsert_var(var_scope, st.data.for.key_ident, rec.data.mp.key_type) or {}
		}
		return
	}
	if rec.kind == .string_type {
		c.upsert_var(var_scope, st.data.for.ident, c.types_reg.add_primitive(.u8)) or {}
		if st.data.for.key_ident != '' {
			c.upsert_var(var_scope, st.data.for.key_ident, c.types_reg.add_primitive(.int)) or {}
		}
	}
}

// infer_array_elem_type returns the element TypeId of the array init `e`, reporting the
// element type errors the host reports here (`cat/types.v`).
// NOTE: the port's parser records the ARRAY type on the `[]T{...}` form and the element type
// on `[a, b]` (`vm/compiler_expr.w array_init_tid` makes the same distinction), so a declared
// array type unwraps one level here. The host records the element type in both cases.
fn (c &Cat) infer_array_elem_type(code_ast &ast.Ast, e ast.Expr, scope_id string) types.TypeId {
	given := e.data.array_ini.tid
	if e.data.array_ini.exprs.len == 0 || !(given <= 0 || c.types_reg.is_unknown(given)) {
		declared_elem := e.data.array_ini.tid
		elem := c.facts.resolve_type(c.infer.resolve_type(declared_elem, scope_id), scope_id, ptr: false)
		d := c.first_deferred(elem) or { 0 }
		if d > 0 {
			if !c.rewrite_state.is_comptime_compile {
				c.error_type(code_ast, 'unknown array element type `${c.types_reg.bare_ident(d)}`'@error,
					pos: e.pos
				)
			}
			return c.types_reg.tid_unknown()
		}
		if c.types_reg.kind_of(elem) == .alias_type {
			// NOTE: an alias element keeps the form the source wrote. The port's backends type
			// a local from its declaration and resolve a method through the alias' own scope,
			// which the resolved `alias_type` record no longer names
			// (`tests/common/alias_of_array.w`)
			return declared_elem
		}
		return elem
	}
	first := code_ast.expr(e.data.array_ini.exprs[0])
	if first.kind == .prefix && first.data.prefix.operator.kind == .amp {
		code_ast.errors << w.make_error(.cat, '`&Type{}` is not allowed inside array literals; declare a variable first: `p := &Type{}`, then use `[p, ...]`',
			pos: e.pos
		)
		return c.types_reg.tid_unknown()
	}
	inferred := c.infer.infer_type_from_expr(code_ast, scope_id, e.data.array_ini.exprs[0]) or {
		code_ast.errors << w.make_error(.cat, err.msg(), pos: e.pos)
		return c.types_reg.tid_unknown()
	}
	elem := c.types_reg.default_type(c.infer.resolve_type(inferred, scope_id))
	d := c.first_deferred(elem) or { 0 }
	if d > 0 {
		if !c.rewrite_state.is_comptime_compile {
			c.error_type(code_ast, 'unknown array element type `${c.types_reg.bare_ident(d)}`'@error,
				pos: e.pos
			)
		}
		return c.types_reg.tid_unknown()
	}
	return elem
}

// find_struct_decl returns the declaration of struct/union type `tid`, or `none`.
// NOTE: port: the host searches the program AST and then every module AST
fn (c &Cat) find_struct_decl(code_ast &ast.Ast, tid types.TypeId) ?&ast.StructDeclData {
	rec := c.types_reg.get(tid)
	if rec.kind != .struct_type && rec.kind != .union_type {
		return none
	}
	if code_ast.scope_id == rec.data.st.scope_id {
		return struct_decl_in(code_ast, rec)
	}
	for _, m in c.facts.modules {
		if m.code_ast.scope_id == rec.data.st.scope_id {
			return struct_decl_in(m.code_ast, rec)
		}
	}
	return none
}

// struct_decl_in returns the top level declaration of the struct/union record `rec` in `code_ast`.
fn struct_decl_in(code_ast &ast.Ast, rec types.TypeRec) ?&ast.StructDeclData {
	for _, sid in code_ast.body {
		if code_ast.stmt_kind(sid) != .struct_decl {
			continue
		}
		sd := code_ast.struct_decl_data(code_ast.stmt(sid))
		if sd.ident == rec.data.st.ident && sd.scope_id == rec.data.st.scope_id {
			return sd
		}
	}
	return none
}

// check_params_struct_by_ref reports a `@[params]` struct taken by reference as a parameter.
// NOTE: the host checks this while registering the signature in `register_fn_expr`; the
// port's per fn entry point is `resolve_types_fn`.
fn (c &Cat) check_params_struct_by_ref(code_ast &ast.Ast, fe ast.Expr) {
	scope_id := code_ast.fn_data(fe).scope_id
	for i, parameter in code_ast.fn_data(fe).params {
		if code_ast.fn_data(fe).is_method && i == 0 {
			// Exception to a rule: allow struct with `@[params]` as a reference if a receiver
			continue
		}
		unwrapped := c.facts.resolve_type(parameter.tid, scope_id, ptr: false, alias: true)
		if !c.types_reg.is_ref(unwrapped) {
			continue
		}
		base := c.facts.resolve_type(c.types_reg.with_refs(unwrapped, 0), scope_id, ptr: false, alias: true)
		rec := c.types_reg.get(base)
		if rec.kind != .struct_type {
			continue
		}
		decl := c.find_struct_decl(code_ast, base) or { continue }
		if decl.attributes.has(w.c_attr_params) {
			c.error_type(code_ast, '`@[params]` struct `${rec.data.st.ident}` must not be passed by reference'@error,
				pos:     parameter.pos
				details: w.Details{
					text: 'use `${parameter.ident} ${rec.data.st.ident}` instead of `${parameter.ident} ${c.types_reg.ident(parameter.tid)}`'
				}
			)
		}
	}
}

// method_receiver_ident returns the ident a method on receiver type `tid` registers under
// (`global.<ident>.<method>`).
// NOTE: port: the host's `types.Type.method_receiver_ident`, over a TypeId
fn (c &Cat) method_receiver_ident(tid types.TypeId) string {
	if c.types_reg.is_ref(tid) {
		base := c.types_reg.get(c.types_reg.with_refs(tid, 0))
		if base.kind == .primitive || base.kind == .void_type {
			return c.types_reg.ident(tid)
		}
	}
	return c.types_reg.ident(c.types_reg.with_refs(tid, 0))
}

// signature_has_unresolved_fixed_array returns `true` if any parameter or return type is a `[<length expr>]T`.
// NOTE: port: the host's `ast.FnExpr.signature_has_unresolved_fixed_array`, over TypeIds
fn (c &Cat) signature_has_unresolved_fixed_array(fd &ast.FnExprData) bool {
	for _, param in fd.params {
		if c.types_reg.has_deferred(param.tid, fixed_array_only: true) {
			return true
		}
	}
	if fd.return_tid > 0 {
		return c.types_reg.has_deferred(fd.return_tid, fixed_array_only: true)
	}
	return false
}

fn (c &Cat) register_fn_expr(code_ast &ast.Ast, st ast.Stmt, fe ast.Expr) ! {
	scope_id := st.data.decl.scope_id
	// NOTE: we defer registration if the signature contains an unresolved FixedArray size
	if c.signature_has_unresolved_fixed_array(code_ast.fn_data(fe)) {
		return
	}
	// Skip registration on successive calls.
	// the fn type was registered in either the receiver's nested scope (methods) or the parent scope
	receiver_base_ident := if code_ast.fn_data(fe).is_method && code_ast.fn_data(fe).params.len > 0 {
		c.method_receiver_ident(code_ast.fn_data(fe).params[0].tid)
	} else {
		''
	}

	// NOTE: User methods live at `<scope>.[]Type`. builtin `array` struct methods live at `<scope>.array`.
	// NOTE: User methods live at `<scope>.#[K]V`. builtin `map` struct methods live at `<scope>.map`.
	if code_ast.fn_data(fe).is_method && !c.check_builtin_member_shadow(code_ast, st, scope_id, receiver_base_ident) {
		return
	}
	target_scope_id := if code_ast.fn_data(fe).is_method {
		if receiver_base_ident == '' {
			scope_id
		} else {
			c.facts.intern('${scope_id}.${receiver_base_ident}'@(c.allocator))
		}
	} else {
		scope_id
	}
	if code_ast.fn_data(fe).is_method && st.data.decl.ident in w.c_op_method_idents {
		if !c.check_op_method(code_ast, st, fe, target_scope_id, receiver_base_ident) {
			return
		}
	}
	if c.facts.find_in_scope(st.data.decl.ident, target_scope_id).found() {
		return
	}
	if code_ast.fn_data(fe).is_method {
		if c.check_alias_method_shadow(code_ast, st, scope_id, receiver_base_ident, code_ast.fn_data(fe).attributes.has(w.c_attr_shadow)) {
			return
		}
	}

	params := []ast.FnParam{cap: code_ast.fn_data(fe).params.len, @allocator: code_ast.allocator}
	for _, p in code_ast.fn_data(fe).params {
		resolved := p
		resolved.tid = c.infer.resolve_type(p.tid, scope_id)
		params << resolved
	}
	resolved_return := if code_ast.fn_data(fe).return_tid > 0 { c.infer.resolve_type(code_ast.fn_data(fe).return_tid, scope_id) } else { code_ast.fn_data(fe).return_tid }

	for _, p in params {
		if c.types_reg.has_deferred(p.tid) {
			params.free()
			return
		}
	}
	if resolved_return > 0 && c.types_reg.has_deferred(resolved_return) {
		params.free()
		return
	}
	if code_ast.fn_data(fe).is_method && params.len > 0 {
		receiver := params[0]
		recv_type := c.facts.resolve_type(receiver.tid, scope_id, ptr: false, alias: true)
		if c.types_reg.is_ref(recv_type) {
			recv_base := c.facts.resolve_type(c.types_reg.with_refs(recv_type, 0), scope_id, ptr: false, alias: true)
			if c.types_reg.kind_of(recv_base) == .enum_type {
				// TODO: dereference the receiver instead??
				base_ident := c.types_reg.bare_ident(recv_base)
				c.error_type(code_ast, 'a method on `enum ${base_ident}` can only be receiver by value'@error,
					pos:     receiver.pos
					details: w.Details{
						text: 'use `${receiver.ident} ${base_ident}` instead of `${receiver.ident} ${c.types_reg.ident(receiver.tid)}`'
					}
				)
			}
		}
	}
	// Patch AST so c.infer_type / comptime_checker see resolved types directly.
	patched_fn := fe
	code_ast.fn_data(patched_fn).params = params
	code_ast.fn_data(patched_fn).return_tid = resolved_return
	code_ast.set_expr(st.data.decl.value, patched_fn)
	c.check_params_struct_by_ref(code_ast, patched_fn)

	fn_params := []types.ParamRec{cap: params.len, @allocator: c.types_reg.allocator}
	for _, p in params {
		fn_params << types.ParamRec{ident: p.ident, tid: p.tid, is_variadic: p.is_variadic}
	}
	fn_foreign := types.Foreign{}
	if code_ast.fn_data(fe).foreign_lib != '' {
		foreign_lib := code_ast.fn_data(fe).foreign_lib
		lib_type := c.facts.find_var(foreign_lib, scope_id)
		if lib_type <= 0 {
			return error('(${@code.file}:${@code.line}) `\$foreign ${foreign_lib}` for "${st.data.decl.ident}": library not declared via `\$system_library` / `\$library`: not found'@error)
		}
		if c.types_reg.kind_of(lib_type) != .ffi_lib {
			return error('(${@code.file}:${@code.line}) `\$foreign ${foreign_lib}` for "${st.data.decl.ident}": "${foreign_lib}" is not an FFI library'@error)
		}
		fn_foreign = c.make_foreign(lib_type, code_ast.fn_data(fe).foreign_symbol, code_ast.fn_data(fe).foreign_getter, code_ast.fn_data(fe).value)
	}

	fn_type := c.types_reg.add(types.TypeRec{
		kind: .fn_type
		data: types.TypeData{
			fnt: types.FnData{
				params:      fn_params
				return_type: resolved_return
				foreign:     fn_foreign
				is_noreturn: code_ast.fn_data(fe).attributes.has(w.c_attr_noreturn)
			}
		}
	})
	if !c.facts.insert(target_scope_id, facts.ObjectRec{
		kind:  .fn_obj
		ident: st.data.decl.ident
		tid:   fn_type
	}) {
		return error('(${@code.file}:${@code.line}) error inserting fn "${st.data.decl.ident}" to scope "${target_scope_id}"'@error)
	}

	body_scope := c.fn_body_scope_id(code_ast, patched_fn)
	for _, parameter in params {
		c.upsert_var(body_scope, parameter.ident, parameter.tid)!
	}
}

// fn_body_scope_id returns the scope the locals (and parameters) of `fe`'s body live in.
// NOTE: port: the host's `FnExpr.scope_id()`, the parser names the scope when it opens the body
fn (c &Cat) fn_body_scope_id(code_ast &ast.Ast, fe ast.Expr) string {
	body := code_ast.stmt(code_ast.fn_data(fe).body)
	if body.kind == .block && body.data.block.scope_id != '' {
		return body.data.block.scope_id
	}
	return ast.fn_scope_id(c.types_reg, code_ast.fn_data(fe))
}

// register_fn_literals_in_stmt registers the parameters and body types of the fn literals in the expressions of
// `sid` (e.g. `f(fn (a int) { ... })`). A declared fn (`f := fn () { ... }`) is registered with the fn bodies.
fn (c &Cat) register_fn_literals_in_stmt(code_ast &ast.Ast, sid ast.StmtId, scope_id string) {
	st := code_ast.stmt(sid)
	exprs := code_ast.stmt_exprs(sid, c.allocator)
	for _, expr_id in exprs {
		fns := code_ast.fn_literals_in(expr_id, c.allocator)
		for _, fn_id in fns {
			if st.kind == .decl && fn_id == st.data.decl.value {
				continue
			}
			e := code_ast.expr(fn_id)
			body_scope := c.fn_body_scope_id(code_ast, e)
			for _, parameter in code_ast.fn_data(e).params {
				c.upsert_var(body_scope, parameter.ident, c.infer.resolve_type(parameter.tid, scope_id)) or {}
			}
			c.resolve_types_block(code_ast, code_ast.fn_data(e).body, body_scope)
		}
		fns.free()
	}
	exprs.free()
}

// refresh_deferred_var refreshes a `Var` that was previously registered as `Deferred`.
// NOTE: An earlier pass may have registered the var *before* an `$import`ed module's types existed
// (e.g. `x :mod.Alias: ...` registered before `mod` is compile time imported)
fn (c &Cat) refresh_deferred_var(st ast.Stmt) {
	if c.types_reg.is_unknown(st.data.decl.type_hint_tid) || st.data.decl.type_hint_tid <= 0 {
		return
	}
	r := c.facts.find_in_scope(st.data.decl.ident, st.data.decl.scope_id)
	if !r.found() {
		return
	}
	existing := c.facts.object_at(r.si, r.oi)
	// `x :[2]mod.T: ...` registered before `mod` is imported contains `Deferred` element type
	if existing.kind != .var_obj || !c.types_reg.has_deferred(existing.tid, deferred_only: true) {
		return
	}
	var := c.make_var_from_type_hint(st) or { return }
	if c.types_reg.has_deferred(var.tid, deferred_only: true) {
		return
	}
	_ = c.facts.update(st.data.decl.scope_id, var)
}

// check_fn_value_redeclaration checks if `st` redeclares a value with the same name as `existing`.
fn (c &Cat) check_fn_value_redeclaration(code_ast &ast.Ast, st ast.Stmt, existing facts.ObjectRec) {
	if st.data.decl.value == ast.c_nothing {
		return
	}
	value_expr := code_ast.expr(st.data.decl.value)
	// `x :: fn () {...}` and `x :: $if ... { <fn> }` register as functions themselves
	if value_expr.kind == .fn_expr || value_expr.kind == .comptime_expr {
		return
	}
	if existing.kind != .fn_obj {
		return
	}
	c.error_type(code_ast, 'shadowing of existing function `${st.data.decl.ident}` is not allowed'@error,
		pos:     st.pos
		details: w.Details{
			text: 'a function and a value can not share the same name `${st.data.decl.ident}`, rename one of them'
		}
	)
}

// register_decl_var inserts a `Var` for a non-function `DeclStmt` based on inferring the AST.
// Any solvable `Deferred`s are/should be resolved during registering.
fn (c &Cat) register_decl_var(code_ast &ast.Ast, st ast.Stmt) ! {
	if st.data.decl.value == ast.c_nothing && st.data.decl.foreign_lib == '' {
		panic('(${@code.file}:${@code.line}) unexpected: `register_decl_var` argument state')
	}
	scope_id := st.data.decl.scope_id
	r := c.facts.find_in_scope(st.data.decl.ident, scope_id)
	if r.found() {
		c.check_fn_value_redeclaration(code_ast, st, c.facts.object_at(r.si, r.oi))
		return
	}

	hint := st.data.decl.type_hint_tid
	if hint > 0 && c.types_reg.kind_of(hint) == .err {
		c.error_type(code_ast, c.types_reg.get(hint).data.err.ident, pos: st.pos)
		return
	}

	if hint > 0 && !c.types_reg.is_unknown(hint) {
		var := c.make_var_from_type_hint(st)!
		// NOTE: we defer registration of [<const>]T because it resolves later (when the type of <const> is known)
		if c.types_reg.has_deferred(var.tid, fixed_array_only: true) {
			return
		}
		if !c.facts.insert(scope_id, var) {
			return error('error inserting var "${st.data.decl.ident}" to scope "${scope_id}"'@error)
		}
		return
	}

	value_expr := code_ast.expr(st.data.decl.value)
	if value_expr.kind == .fn_expr {
		// fn / method declarations register via `register_fn_expr`
		return
	}

	// `x :: $if ... { ... }` of an FnExpr type registers as a Type, not a Var
	if value_expr.kind == .comptime_expr && value_expr.data.ct.ct_ident == .if {
		t := c.infer.infer_type_from_expr(code_ast, scope_id, st.data.decl.value) or { 0 }
		if t > 0 {
			resolved := c.infer.resolve_type(t, scope_id)
			if c.types_reg.kind_of(resolved) == .fn_type {
				if !c.facts.insert(scope_id, facts.ObjectRec{
					kind:  .fn_obj
					ident: st.data.decl.ident
					tid:   resolved
				}) {
					return error('error inserting fn "${st.data.decl.ident}" to scope "${scope_id}"'@error)
				}
				return
			}
		}
	}

	inferred := c.infer.infer_type_from_expr(code_ast, scope_id, st.data.decl.value) or {
		// error on `p := &Color{}` where `Color` is an enum
		if value_expr.kind == .prefix && value_expr.data.prefix.operator.kind == .amp {
			right := code_ast.expr(value_expr.data.prefix.right)
			if right.kind == .struct_init {
				c.error_type(code_ast, '(${@code.file}:${@code.line}) ${err.msg()}', pos: value_expr.pos)
			}
		}
		return
	}

	if inferred == c.types_reg.tid_nil() {
		// NOTE: Skip "bare" `nil` values with no type hint
		// it is a checker 'declaring a variable `nil` without a type is not allowed' error.
		return
	}

	final_type := c.types_reg.default_type(c.infer.resolve_type(inferred, scope_id))
	if final_type <= 0 || c.types_reg.is_unknown(final_type) || c.types_reg.has_deferred(final_type) {
		// Still has unresolved types, so we skip it
		return
	}
	if !c.facts.insert(scope_id, facts.ObjectRec{
		kind:  .var_obj
		ident: st.data.decl.ident
		tid:   final_type
		hints: st.data.decl.hints
	}) {
		return error('error inserting var "${st.data.decl.ident}" to scope "${scope_id}"'@error)
	}
}

// make_var_from_type_hint returns `Var{ident, type, ?foreign}` for a `x :T: ...` declaration.
fn (c &Cat) make_var_from_type_hint(st ast.Stmt) !facts.ObjectRec {
	scope_id := st.data.decl.scope_id
	var := facts.ObjectRec{
		kind:  .var_obj
		ident: st.data.decl.ident
		tid:   c.infer.resolve_type(st.data.decl.type_hint_tid, scope_id)
		hints: st.data.decl.hints
	}
	if st.data.decl.foreign_lib != '' {
		foreign_lib := st.data.decl.foreign_lib
		foreign_symbol := st.data.decl.foreign_symbol
		lib_type := c.facts.find_var(foreign_lib, scope_id)
		if lib_type <= 0 {
			return error('(${@code.file}:${@code.line}) `\$foreign ${foreign_lib}` for "${st.data.decl.ident}": library not declared via `\$system_library` / `\$library`: not found'@error)
		}
		if c.types_reg.kind_of(lib_type) != .ffi_lib {
			return error('(${@code.file}:${@code.line}) `\$foreign ${foreign_lib}` for "${st.data.decl.ident}": "${foreign_lib}" is not an FFI library'@error)
		}
		if st.data.decl.foreign_getter {
			if c.types_reg.is_ref(var.tid) {
				return error('(${@code.file}:${@code.line}) `\$foreign ${foreign_lib} fn \'${foreign_symbol}\'` for "${st.data.decl.ident}": getter vars must be a non-reference primitive type, got "${c.types_reg.ident(var.tid)}"'@error)
			}
			if c.types_reg.kind_of(var.tid) != .primitive {
				return error('(${@code.file}:${@code.line}) `\$foreign ${foreign_lib} fn \'${foreign_symbol}\'` for "${st.data.decl.ident}": getter vars must be a primitive type (int, u32, f64, ...), got "${c.types_reg.ident(var.tid)}"'@error)
			}
		}
		var.foreign = c.make_foreign(lib_type, foreign_symbol, st.data.decl.foreign_getter, st.data.decl.ident)
	}
	return var
}

// make_foreign returns the `types.Foreign` of a `$foreign <lib>` binding `ident` of library type `lib_type`.
// `dlopen`/`dlsym` read C strings
// NOTE: port: `Foreign` carries the library inline and the symbol is never empty, the host defaults it
fn (c &Cat) make_foreign(lib_type types.TypeId, symbol string, is_getter bool, ident string) types.Foreign {
	lib := c.types_reg.get(lib_type).data.ffi
	sym := if symbol == '' { ident } else { symbol }
	return types.Foreign{
		type:      lib_type
		symbol:    c.facts.intern(sym.clone(c.allocator))
		is_getter: is_getter
		lib:       c.facts.intern(lib.ident.clone(c.allocator))
		is_system: !lib.ffi_user
	}
}

fn (c &Cat) resolve_types_fn(code_ast &ast.Ast, fe ast.Expr) {
	c.resolve_types_block(code_ast, code_ast.fn_data(fe).body, code_ast.fn_data(fe).scope_id)
}

fn (c &Cat) resolve_types_block(code_ast &ast.Ast, stmt_id ast.StmtId, scope_id string) {
	if stmt_id == ast.c_nothing {
		return
	}
	st := code_ast.stmt(stmt_id)
	if st.kind == .block {
		inner_scope := if st.data.block.is_scoped { st.data.block.scope_id } else { scope_id }
		c.resolve_types_in(code_ast, st.data.block.body, inner_scope)
		return
	}
	c.resolve_types_stmt(code_ast, stmt_id, scope_id)
}

fn (c &Cat) resolve_types_in_or_blocks(code_ast &ast.Ast, expr_id ast.ExprId, scope_id string) {
	if expr_id == ast.c_nothing {
		return
	}
	e := code_ast.expr(expr_id)
	match e.kind {
		.call {
			c.resolve_types_in_or_blocks(code_ast, e.data.call.left, scope_id)
			for _, arg_id in e.data.call.exprs {
				c.resolve_types_in_or_blocks(code_ast, arg_id, scope_id)
			}
			if e.data.call.or_block != ast.c_nothing {
				c.resolve_types_block(code_ast, e.data.call.or_block, scope_id)
			}
		}
		.prefix {
			c.resolve_types_in_or_blocks(code_ast, e.data.prefix.right, scope_id)
		}
		.infix {
			rights := []ast.ExprId{@allocator: code_ast.allocator}
			rights << e.data.infix.right
			leaf_id := e.data.infix.left
			for {
				leaf := code_ast.expr(leaf_id)
				if leaf.kind != .infix {
					break
				}
				rights << leaf.data.infix.right
				leaf_id = leaf.data.infix.left
			}
			c.resolve_types_in_or_blocks(code_ast, leaf_id, scope_id)
			for i := rights.len - 1; i >= 0; i-- {
				c.resolve_types_in_or_blocks(code_ast, rights[i], scope_id)
			}
			rights.free()
		}
		.assign {
			c.resolve_types_in_or_blocks(code_ast, e.data.infix.left, scope_id)
			c.resolve_types_in_or_blocks(code_ast, e.data.infix.right, scope_id)
		}
		.group, .cast_expr {
			c.resolve_types_in_or_blocks(code_ast, e.data.group.left, scope_id)
		}
		.member {
			c.resolve_types_in_or_blocks(code_ast, e.data.ident.left, scope_id)
		}
		.index {
			c.resolve_types_in_or_blocks(code_ast, e.data.index.left, scope_id)
			c.resolve_types_in_or_blocks(code_ast, e.data.index.right, scope_id)
			if e.data.index.or_block != ast.c_nothing {
				c.resolve_types_block(code_ast, e.data.index.or_block, scope_id)
			}
		}
		.string_inter {
			for _, sub in code_ast.sinter_data(e).exprs {
				c.resolve_types_in_or_blocks(code_ast, sub, scope_id)
			}
		}
		.array_init {
			for _, sub in e.data.array_ini.exprs {
				c.resolve_types_in_or_blocks(code_ast, sub, scope_id)
			}
		}
		.struct_init {
			for _, kv in e.data.struct_ini.kvs {
				c.resolve_types_in_or_blocks(code_ast, kv.value, scope_id)
			}
		}
		.if_expr {
			c.resolve_types_in_or_blocks(code_ast, e.data.if.cond, scope_id)

			c.resolve_types_if(code_ast, e, scope_id) // for locals declared in branch bodies. e.g. `return if ... { x := 1  x }`
		}
		else {}
	}
}

fn (c &Cat) resolve_types_if(code_ast &ast.Ast, e ast.Expr, scope_id string) {
	c.resolve_types_block(code_ast, e.data.if.body, scope_id)
	for _, ei in e.data.if.elseif {
		c.resolve_types_block(code_ast, ei.body, scope_id)
	}
	if e.data.if.else_id != ast.c_nothing {
		c.resolve_types_block(code_ast, e.data.if.else_id, scope_id)
	}
}

// infer_type returns the type of `id` looked up from `code_ast`'s scope, `none` if it can not be inferred.
fn (c &Cat) infer_type(code_ast &ast.Ast, id ast.ExprId) ?types.TypeId {
	return c.infer.infer_type_from_expr(code_ast, code_ast.scope_id, id) or { return none }
}

// is_optional_trailing_param returns `true` if `ptype` is a `@[params]` struct (a trailing
// parameter the call may leave out).
fn (c &Cat) is_optional_trailing_param(code_ast &ast.Ast, ptype types.TypeId, key string) bool {
	resolved := c.types_reg.default_type(c.facts.resolve_type(ptype, key, ptr: false, alias: true))
	if c.types_reg.kind_of(resolved) == .struct_type {
		if decl := c.find_struct_decl(code_ast, resolved) {
			return decl.attributes.has(w.c_attr_params)
		}
	}
	return false
}

// resolve_call_fn_type returns the fn type of `call`'s callee, `none` if it cannot be resolved.
fn (c &Cat) resolve_call_fn_type(code_ast &ast.Ast, call ast.Expr) ?types.TypeId {
	if call.data.call.scope_id == '' {
		return none
	}
	callee := code_ast.expr(call.data.call.left)
	if callee.kind == .fn_expr {
		// `fn (a int) { ... }(1)`
		return c.infer.infer_type_from_expr(code_ast, call.data.call.scope_id, call.data.call.left) or { return none }
	}
	if callee.kind == .ident {
		t := c.facts.find_fn_tid(callee.data.ident.value, callee.data.ident.scope_id, skip_type_scopes: true)
		if t > 0 {
			ft := c.types_reg.unwrap_alias(t)
			if c.types_reg.kind_of(ft) == .fn_type {
				return ft
			}
		}
		return c.find_poly_template_fn_type(callee.data.ident.value, callee.data.ident.scope_id)
	}
	if callee.kind == .member {
		left := code_ast.expr(callee.data.ident.left)
		if left.kind == .ident {
			if module_ast := c.facts.module_ast_of(left.data.ident.value, callee.data.ident.scope_id) {
				mod_scope := module_ast.scope_id
				t := c.facts.find_fn_tid(callee.data.ident.value, mod_scope)
				if t > 0 {
					ft := c.types_reg.unwrap_alias(t)
					if c.types_reg.kind_of(ft) == .fn_type {
						return ft
					}
				}
				return c.find_poly_template_fn_type(callee.data.ident.value, mod_scope)
			}
		}
		if callee.data.ident.scope_id == '' {
			return none
		}
		// `resolve_access` may already have resolved the method (skip inferring again the receiver)
		if access := c.facts.access_table.access_of(code_ast.scope_id, call.data.call.left) {
			if access.kind == .method && access.method_scope_id != '' {
				ms := access.method_scope_id
				dot := -1
				for k := int(ms.len) - 1; k >= 0; k-- {
					if ms[k] == u8(46) {
						dot = k
						break
					}
				}
				if dot > 0 {
					// NOTE: allocation free view...
					ms_scope := w.str_view(ms, 0, dot)
					r := c.facts.find_in_scope(callee.data.ident.value, ms_scope)
					if r.found() {
						obj := c.facts.object_at(r.si, r.oi)
						if obj.kind == .fn_obj && obj.tid > 0 {
							ft := c.types_reg.unwrap_alias(obj.tid)
							if c.types_reg.kind_of(ft) == .fn_type {
								return ft
							}
						}
					}
				}
			}
		}
		if mt := c.infer.resolve_method_fn_type(code_ast, callee.data.ident.scope_id, callee) {
			if c.types_reg.kind_of(mt) == .fn_type {
				return mt
			}
		}
		return none
	}
	return none
}

// find_poly_template_fn_type returns the fn type of the `$T` template named `ident` visible from `scope_id`.
fn (c &Cat) find_poly_template_fn_type(ident string, scope_id string) ?types.TypeId {
	k := scope_id
	for {
		probe := '${k}.${ident}' // scratch
		if tmpl := c.decls.poly_templates[probe] {
			context.@allocator.free(probe.str)
			return c.poly_template_fn_type(tmpl)
		}
		context.@allocator.free(probe.str)
		if k == '' {
			break
		}
		k = facts.parent_scope_id(k)
	}
	return none
}

// poly_template_fn_type returns the `FnType` of `tmpl`'s fn declaration signature.
fn (c &Cat) poly_template_fn_type(tmpl &PolyTemplate) ?types.TypeId {
	decl := tmpl.src.stmt(tmpl.decl_id)
	if decl.kind != .decl {
		return none
	}
	fn_e := tmpl.src.expr(decl.data.decl.value)
	if fn_e.kind != .fn_expr {
		return none
	}
	params := []types.ParamRec{cap: tmpl.src.fn_data(fn_e).params.len, @allocator: c.types_reg.allocator}
	for _, p in tmpl.src.fn_data(fn_e).params {
		pt := p.tid
		rec := c.types_reg.get(pt)
		if rec.kind == .deferred && rec.data.named.poly_args.len == 0 && !rec.data.named.has_module_prefix {
			pt = c.types_reg.add_tref(rec.data.named.scope_id, rec.data.named.ident, rec.refs)
		}
		params << types.ParamRec{ident: p.ident, tid: pt, is_variadic: p.is_variadic}
	}
	return c.types_reg.add_fn(params, tmpl.src.fn_data(fn_e).return_tid, 0)
}

// collect_decl_deps_stmt records the top level declarations statement `stmt_id` refers to as
// dependencies of `caller_fqi`.
fn (c &Cat) collect_decl_deps_stmt(code_ast &ast.Ast, stmt_id ast.StmtId, caller_fqi string, decl_scope string) {
	if stmt_id == ast.c_nothing {
		return
	}
	stmt := code_ast.stmt(stmt_id)
	match stmt.kind {
		.block {
			for _, s in stmt.data.block.body {
				c.collect_decl_deps_stmt(code_ast, s, caller_fqi, decl_scope)
			}
		}
		.expr_stmt {
			c.collect_decl_deps_expr(code_ast, stmt.data.es.expr, caller_fqi, decl_scope)
		}
		.decl {
			c.collect_decl_deps_type(code_ast, stmt.data.decl.type_hint_tid, caller_fqi, decl_scope)
			c.collect_decl_deps_expr(code_ast, stmt.data.decl.value, caller_fqi, decl_scope)
			c.dep_locals[stmt.data.decl.ident] = true
		}
		.assert_stmt {
			c.collect_decl_deps_expr(code_ast, stmt.data.es.expr, caller_fqi, decl_scope)
			c.collect_decl_deps_expr(code_ast, stmt.data.es.message, caller_fqi, decl_scope)
		}
		.print_stmt {
			c.collect_decl_deps_expr(code_ast, stmt.data.print.expr, caller_fqi, decl_scope)
		}
		.for_stmt {
			c.collect_decl_deps_stmt(code_ast, stmt.data.for.init, caller_fqi, decl_scope)
			c.collect_decl_deps_expr(code_ast, stmt.data.for.cond, caller_fqi, decl_scope)
			c.collect_decl_deps_expr(code_ast, stmt.data.for.incr, caller_fqi, decl_scope)
			c.collect_decl_deps_stmt(code_ast, stmt.data.for.stmt_body, caller_fqi, decl_scope)
		}
		.return_stmt {
			c.collect_decl_deps_expr(code_ast, stmt.data.es.expr, caller_fqi, decl_scope)
		}
		.context_push, .defer_stmt {
			c.collect_decl_deps_stmt(code_ast, stmt.data.defer.stmt_body, caller_fqi, decl_scope)
		}
		.comptime_stmt {
			c.collect_decl_deps_stmt(code_ast, stmt.data.ct.stmt_body, caller_fqi, decl_scope)
		}
		else {}
	}
}

// collect_decl_deps_type collects the type `t` of dependencies of `caller_fqi`.
fn (c &Cat) collect_decl_deps_type(code_ast &ast.Ast, tid types.TypeId, caller_fqi string, decl_scope string) {
	refs := c.make_reach_refs()
	c.comptime_reach_type(code_ast, tid, &refs)
	for ident, _ in refs.idents {
		c.collect_decl_dep(caller_fqi, decl_scope, ident)
	}
	refs.free()
}

// collect_decl_deps_expr records the top level declarations expression `expr_id` refers to as
// dependencies of `caller_fqi`.
fn (c &Cat) collect_decl_deps_expr(code_ast &ast.Ast, expr_id ast.ExprId, caller_fqi string, decl_scope string) {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	match expr.kind {
		.ident {
			if expr.data.ident.value in c.dep_locals {
				return
			}
			c.collect_decl_dep(caller_fqi, decl_scope, expr.data.ident.value)
		}
		.call {
			callee := code_ast.expr(expr.data.call.left)
			if callee.kind == .ident {
				if callee.data.ident.value !in c.dep_locals {
					c.collect_decl_dep(caller_fqi, decl_scope, callee.data.ident.value)
				}
			} else {
				c.collect_decl_deps_expr(code_ast, expr.data.call.left, caller_fqi, decl_scope)
			}
			for _, arg in expr.data.call.exprs {
				c.collect_decl_deps_expr(code_ast, arg, caller_fqi, decl_scope)
			}
		}
		.infix, .assign {
			c.collect_decl_deps_expr(code_ast, expr.data.infix.left, caller_fqi, decl_scope)
			c.collect_decl_deps_expr(code_ast, expr.data.infix.right, caller_fqi, decl_scope)
		}
		.prefix {
			c.collect_decl_deps_expr(code_ast, expr.data.prefix.right, caller_fqi, decl_scope)
		}
		.group, .cast_expr {
			c.collect_decl_deps_expr(code_ast, expr.data.group.left, caller_fqi, decl_scope)
		}
		.index {
			c.collect_decl_deps_expr(code_ast, expr.data.index.left, caller_fqi, decl_scope)
			c.collect_decl_deps_expr(code_ast, expr.data.index.right, caller_fqi, decl_scope)
		}
		.member {
			c.collect_decl_deps_expr(code_ast, expr.data.ident.left, caller_fqi, decl_scope)
		}
		.struct_init {
			c.collect_decl_dep(caller_fqi, decl_scope, expr.data.struct_ini.value)
			for _, kv in expr.data.struct_ini.kvs {
				c.collect_decl_deps_expr(code_ast, kv.value, caller_fqi, decl_scope)
			}
		}
		.array_init {
			c.collect_decl_deps_type(code_ast, expr.data.array_ini.tid, caller_fqi, decl_scope)
			for _, e in expr.data.array_ini.exprs {
				c.collect_decl_deps_expr(code_ast, e, caller_fqi, decl_scope)
			}
			c.collect_decl_deps_expr(code_ast, expr.data.array_ini.init_id, caller_fqi, decl_scope)
			c.collect_decl_deps_expr(code_ast, expr.data.array_ini.cap_id, caller_fqi, decl_scope)
			c.collect_decl_deps_expr(code_ast, expr.data.array_ini.len_id, caller_fqi, decl_scope)
			c.collect_decl_deps_expr(code_ast, expr.data.array_ini.alloc_id, caller_fqi, decl_scope)
		}
		.map_init {
			c.collect_decl_deps_type(code_ast, expr.data.map_ini.key_tid, caller_fqi, decl_scope)
			c.collect_decl_deps_type(code_ast, expr.data.map_ini.value_tid, caller_fqi, decl_scope)
			for _, kv in expr.data.map_ini.kvs {
				c.collect_decl_deps_expr(code_ast, kv.key, caller_fqi, decl_scope)
				c.collect_decl_deps_expr(code_ast, kv.value, caller_fqi, decl_scope)
			}
			c.collect_decl_deps_expr(code_ast, expr.data.map_ini.alloc_id, caller_fqi, decl_scope)
		}
		.if_expr {
			c.collect_decl_deps_expr(code_ast, expr.data.if.cond, caller_fqi, decl_scope)
			c.collect_decl_deps_stmt(code_ast, expr.data.if.body, caller_fqi, decl_scope)
			for _, ei in expr.data.if.elseif {
				c.collect_decl_deps_expr(code_ast, ei.cond, caller_fqi, decl_scope)
				c.collect_decl_deps_stmt(code_ast, ei.body, caller_fqi, decl_scope)
			}
			c.collect_decl_deps_stmt(code_ast, expr.data.if.else_id, caller_fqi, decl_scope)
		}
		.comptime_expr {
			c.collect_decl_deps_expr(code_ast, expr.data.ct.left, caller_fqi, decl_scope)
		}
		.string_inter {
			for _, e in code_ast.sinter_data(expr).exprs {
				c.collect_decl_deps_expr(code_ast, e, caller_fqi, decl_scope)
			}
			c.collect_decl_deps_expr(code_ast, code_ast.sinter_data(expr).at_expr, caller_fqi, decl_scope)
		}
		.fn_expr {
			for _, parameter in code_ast.fn_data(expr).params {
				c.dep_locals[parameter.ident] = true
			}
			c.collect_decl_deps_stmt(code_ast, code_ast.fn_data(expr).body, caller_fqi, decl_scope)
		}
		else {}
	}
}

// collect_decl_dep adds `<decl_scope>.<ident>` as a dependency of `caller_fqi`, unless it is
// `caller_fqi` itself.
// NOTE: port: the host builds `callee_fqi` inline in both arms of `collect_decl_deps_expr`.
fn (c &Cat) collect_decl_dep(caller_fqi string, decl_scope string, ident string) {
	callee_fqi := '${decl_scope}.${ident}'@(c.allocator)
	if callee_fqi != caller_fqi {
		c.solver_add_dep(caller_fqi, callee_fqi)
	}
	c.allocator.free(callee_fqi.str)
}

// unresolved_named_type returns the first undeclared `Deferred` type in `t`.
fn (c &Cat) unresolved_named_type(t types.TypeId, scope_id string) ?types.TypeId {
	d := c.types_reg.first_deferred(t, ignore_poly_args: true) or { return none }
	named := c.types_reg.get(d).data.named
	lookup := if named.scope_id != '' { named.scope_id } else { scope_id }
	if c.facts.find_type(named.ident, lookup, module_local: named.has_module_prefix) > 0 {
		return none
	}
	return d
}

// check_unresolved_types checks `code_ast` for used types that are never declared anywhere.
fn (c &Cat) check_unresolved_types(code_ast &ast.Ast) {
	n_stmts := code_ast.stmts.len
	for i := 1; i < n_stmts; i++ {
		st := code_ast.stmts[i]
		if st.kind == .decl {
			if d := c.unresolved_named_type(st.data.decl.type_hint_tid, st.data.decl.scope_id) {
				c.error_type(code_ast, 'unknown type `${c.types_reg.get(d).data.named.ident}` for `${st.data.decl.ident}`'@error,
					pos: st.pos
				)
			}
		} else if st.kind == .struct_decl {
			for _, field in code_ast.struct_decl_data(st).struct_fields {
				if d := c.unresolved_named_type(field.tid, code_ast.struct_decl_data(st).scope_id) {
					c.error_type(code_ast, 'unknown type `${c.types_reg.get(d).data.named.ident}` for field `${field.ident}`'@error,
						pos: field.pos
					)
				}
			}
		} else if st.kind == .alias_decl {
			if d := c.unresolved_named_type(st.data.alias_decl.target_tid, st.data.alias_decl.scope_id) {
				c.error_type(code_ast, 'unknown type `${c.types_reg.get(d).data.named.ident}` for alias `${st.data.alias_decl.ident}`'@error,
					pos: st.pos
				)
			}
		}
	}
	n_exprs := code_ast.exprs.len
	for i := 1; i < n_exprs; i++ {
		e := code_ast.exprs[i]
		if e.kind != .fn_expr {
			continue
		}
		for _, param in code_ast.fn_data(e).params {
			if d := c.unresolved_named_type(param.tid, code_ast.fn_data(e).scope_id) {
				c.error_type(code_ast, 'unknown type `${c.types_reg.get(d).data.named.ident}` for parameter `${param.ident}`'@error,
					pos: e.pos
				)
			}
		}
		if code_ast.fn_data(e).return_tid > 0 {
			if d := c.unresolved_named_type(code_ast.fn_data(e).return_tid, code_ast.fn_data(e).scope_id) {
				c.error_type(code_ast, 'unknown return type `${c.types_reg.get(d).data.named.ident}`'@error, pos: e.pos)
			}
		}
	}
}
