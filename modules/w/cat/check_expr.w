// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.token
$import w.types

@[inline]
fn (c &Cat) set_type(id ast.ExprId, tid types.TypeId) {
	c.fn_ctx.unit.types.set(id, tid)
}

@[inline]
fn (c &Cat) type_of(id ast.ExprId) types.TypeId {
	return c.fn_ctx.unit.types.get(id)
}

// check_expr checks expression `id`, sets and returns its type. `expected_type` is the type from context, or `0`.
fn (c &Cat) check_expr(id ast.ExprId, expected_type types.TypeId) types.TypeId {
	if id == ast.c_nothing {
		return 0
	}
	tid := c.check_expr_kind(id, expected_type)
	c.set_type(id, tid)
	return tid
}

fn (c &Cat) check_expr_kind(id ast.ExprId, expected_type types.TypeId) types.TypeId {
	unit := c.fn_ctx.unit
	a := unit.code_ast
	e := a.expr(id)
	match e.kind {
		.nil_lit {
			return c.ts.tid_nil()
		}
		.basic_lit {
			return c.check_basic_lit(id, e, expected_type)
		}
		.string_inter {
			inter := a.sinter_data(e)
			for part in inter.exprs {
				part_type := c.check_expr(part, 0)
				c.to_concrete_type(part, part_type)
				if c.is_void(part_type) {
					c.error('`${c.expr_source_snippet(part)}` returns no value and can not be used as a value'@error, a.expr(part).pos)
				}
			}
			if inter.is_comptime {
				for i, part in inter.exprs {
					c.replace_layout_expr(part)
					is_const :: a.expr_kind(part) == .basic_lit || c.const_ident_of(part) != ''
					if !is_const || (i < inter.fmts.len && inter.fmts[i] != '') {
						c.comptime_string_error(e.pos)
						break
					}
				}
			}
			if inter.at_expr != ast.c_nothing {
				c.check_expr(inter.at_expr, 0)
			} else if !inter.is_comptime {
				c.mark_context_used()
			}
			return c.ts.tid_string()
		}
		.ident {
			return c.check_ident(id, e)
		}
		.infix {
			return c.check_infix(id, e, expected_type)
		}
		.prefix {
			return c.check_prefix(id, e, expected_type)
		}
		.assign {
			c.check_assign(id, e)
			return 0
		}
		.call {
			return c.check_call(id, e, expected_type)
		}
		.index {
			return c.check_index(id, e)
		}
		.member {
			return c.check_member(id, e, expected_type)
		}
		.group {
			return c.check_expr(e.data.group.left, expected_type)
		}
		.cast_expr {
			return c.check_cast(id, e)
		}
		.struct_init {
			return c.check_struct_init(id, e, expected_type)
		}
		.array_init {
			// a literal is a value, `&[...]` takes its address
			return c.check_array_init(id, e, c.ts.with_refs(expected_type, 0))
		}
		.map_init {
			// a literal is a value, `&#{...}` takes its address
			return c.check_map_init(id, e, c.ts.with_refs(expected_type, 0))
		}
		.fn_expr {
			fn_data := a.fn_data(e)
			expected_fn_type := c.type_of_unaliased(expected_type)
			if fn_data.return_tid == 0 && expected_fn_type > 0 && c.type_ref_count(expected_fn_type) == 0
				&& c.ts.kind_of(expected_fn_type) == .fn_type {
				// `fn () { return x }` where a `fn () T` is expected returns `T`
				expected_return_type := c.ts.get(expected_fn_type).data.fnt.return_type
				if expected_return_type != types.c_tid_nothing && !c.is_void(expected_return_type) {
					fn_data.return_tid = expected_return_type
				}
			}
			tid :: c.fn_type(unit, fn_data, e.pos)
			c.check_fn_literal_body(fn_data)
			return tid
		}
		.comptime_expr {
			return c.resolve_comptime_expr(id, e, expected_type)
		}
		.context_expr {
			c.mark_context_used()
			return c.type_of_builtin(w.c_builtin_context_ident)
		}
		.enum_value {
			return c.check_enum_value(id, e, expected_type)
		}
		.comptime_const {
			value := c.make_comptime_value_const(unit, e.data.ident.scope_id, e.data.ct_const, e.pos, false) or {
				c.error(err.msg(), e.pos)
				return 0
			}
			a.set_expr(id, c.comptime_literal(value, e.pos))
			return c.check_expr_kind(id, expected_type)
		}
		.if_expr {
			return c.check_if_expr(id, expected_type, true)
		}
		.error_expr, .mark {
			return 0
		}
		.chan_expr {
			c.error('unexpected channel expression'@error, e.pos)
			return 0
		}
	}
}

// comptime_literal returns a literal expression for compile time value `value`.
fn (c &Cat) comptime_literal(value ComptimeValue, pos w.Pos) ast.Expr {
	kind := ast.BasicLitKind.string
	lit_value := ''
	match value.kind {
		.bool {
			kind = .bool
			lit_value = if value.bool_value { 'true' } else { 'false' }
		}
		.int {
			kind = .integer
			lit_value = '${value.int_value}'@(c.fn_ctx.unit.code_ast.allocator)
		}
		.float {
			kind = .float
			lit_value = '${value.float_value}'@(c.fn_ctx.unit.code_ast.allocator)
		}
		else {
			lit_value = value.string_value.clone(c.fn_ctx.unit.code_ast.allocator)
		}
	}
	return ast.Expr{
		kind: .basic_lit
		pos:  pos
		data: ast.ExprData{
			lit: ast.BasicLitData{
				lit_kind: kind
				value:    lit_value
				raw:      lit_value
			}
		}
	}
}

// check_basic_lit checks a literal and returns its type.
fn (c &Cat) check_basic_lit(id ast.ExprId, e ast.Expr, expected_type types.TypeId) types.TypeId {
	lit :: e.data.lit
	match lit.lit_kind {
		.integer {
			if c.type_ref_count(expected_type) == 0
				&& (c.type_prim(expected_type).is_integer() || c.type_prim(expected_type).is_float()) {
				c.convert_type(id, c.ts.add_primitive(.untyped_int), expected_type)
				return expected_type
			}
			return c.ts.add_primitive(.untyped_int)
		}
		.float {
			if c.type_ref_count(expected_type) == 0 && c.type_prim(expected_type).is_float() {
				c.convert_type(id, c.ts.add_primitive(.untyped_float), expected_type)
				return expected_type
			}
			return c.ts.add_primitive(.untyped_float)
		}
		.bool {
			if c.type_prim(expected_type) == .bool {
				return expected_type
			}
			return c.ts.add_primitive(.untyped_bool)
		}
		.rune {
			if c.type_ref_count(expected_type) == 0 && c.type_prim(expected_type).is_integer() {
				c.convert_type(id, c.ts.add_primitive(.untyped_rune), expected_type)
				return expected_type
			}
			return c.ts.add_primitive(.untyped_rune)
		}
		.string {
			return c.ts.tid_string()
		}
		.cstring {
			return c.ts.with_refs(c.ts.add_primitive(.char), 1)
		}
	}
}

// convert_type gives untyped value `id` of type `from` type `to` and checks that constants fit.
fn (c &Cat) convert_type(id ast.ExprId, from types.TypeId, to types.TypeId) {
	if id == ast.c_nothing || !c.is_untyped(from) || c.is_untyped(to) {
		return
	}
	prim := c.type_prim(to)
	if prim == .unknown {
		return
	}
	a := c.fn_ctx.unit.code_ast
	e :: a.expr_ref(id)
	match e.kind {
		.basic_lit {
			if e.data.lit.lit_kind == .integer || e.data.lit.lit_kind == .rune {
				if e.data.lit.lit_kind == .integer && prim.is_integer() {
					c.check_int_fits(e.data.lit.value, false, prim, e.pos)
				}
				if e.data.lit.lit_kind == .integer || prim.is_integer() {
					a.expr_ref(id).data.lit.lit_type = prim
				}
			} else if e.data.lit.lit_kind == .float && prim.is_float() {
				a.expr_ref(id).data.lit.lit_type = prim
			}
			c.set_type(id, to)
		}
		.prefix {
			right := e.data.prefix.right
			if e.data.prefix.operator.kind == .dash && a.expr_kind(right) == .basic_lit
				&& a.expr(right).data.lit.lit_kind == .integer && prim.is_integer() {
				c.check_int_fits(a.expr(right).data.lit.value, true, prim, a.expr(id).pos)
				a.expr_ref(right).data.lit.lit_type = prim
				c.set_type(right, to)
			} else {
				c.convert_type(right, c.type_of(right), to)
			}
			c.set_type(id, to)
		}
		.infix {
			operator := e.data.infix.operator.kind
			left := e.data.infix.left
			right := e.data.infix.right
			is_shift :: operator == .left_shift || operator == .right_shift || operator == .unsigned_right_shift
			if is_shift && c.is_float(to) {
				// Do like Go for now.
				// An untyped left operand of *variable* shift is a float if inside a float cast or type hinted
				if !c.is_comptime_number(right) {
					c.error('cannot shift untyped constant of type `${c.type_source_name(to)}`, use an explicit `int(...)` cast'@error, a.expr(left).pos)
				}
				c.set_type(id, c.to_concrete_type(left, c.type_of(left)))
			} else if !(operator == .eq || operator == .ne || operator == .lt || operator == .le || operator == .gt || operator == .ge || operator == .and || operator == .or) {
				c.convert_type(left, c.type_of(left), to)
				if !is_shift {
					c.convert_type(right, c.type_of(right), to)
				}
				c.set_type(id, to)
			}
		}
		.group {
			c.convert_type(e.data.group.left, c.type_of(e.data.group.left), to)
			c.set_type(id, to)
		}
		.ident {
			c.set_type(id, to)
		}
		.if_expr {
			if_data :: e.data.if
			c.convert_branch_value(if_data.body, to)
			for else_if in if_data.elseif {
				c.convert_branch_value(else_if.body, to)
			}
			c.convert_branch_value(if_data.else_id, to)
			c.set_type(id, to)
		}
		.error_expr, .nil_lit, .string_inter, .struct_init, .array_init, .map_init, .assign, .call, .index {}
		.member, .fn_expr, .comptime_expr, .context_expr, .enum_value, .comptime_const, .cast_expr, .mark, .chan_expr {}
	}
}

// convert_branch_value gives the untyped last value of branch block `sid` type `to`.
fn (c &Cat) convert_branch_value(sid ast.StmtId, to types.TypeId) {
	a := c.fn_ctx.unit.code_ast
	if sid == ast.c_nothing || a.stmt_kind(sid) != .block {
		return
	}
	body :: a.stmt(sid).data.block.body
	if body.len == 0 || a.stmt_kind(body[body.len - 1]) != .expr_stmt {
		return
	}
	value := a.stmt(body[body.len - 1]).data.es.expr
	c.convert_type(value, c.type_of(value), to)
}

// to_concrete_type gives untyped value `id` its default type and returns that type.
fn (c &Cat) to_concrete_type(id ast.ExprId, tid types.TypeId) types.TypeId {
	if !c.is_untyped(tid) {
		return tid
	}
	default_type := c.type_of_default(tid)
	if c.type_prim(tid) == .untyped_int {
		// a literal too wide for `int` is an `i64` or `u64`
		if wide := c.wide_literal_type(id) {
			default_type = wide
		}
	}
	c.convert_type(id, tid, default_type)
	if c.is_untyped(c.type_of(id)) {
		c.set_type(id, default_type)
	}
	return default_type
}

// expr_source_snippet returns a short source text of `id` for messages.
fn (c &Cat) expr_source_snippet(id ast.ExprId) string {
	a := c.fn_ctx.unit.code_ast
	e :: a.expr(id)
	match e.kind {
		.ident {
			return e.data.ident.value
		}
		.call {
			callee :: a.expr(e.data.call.left)
			if callee.kind == .ident || callee.kind == .member {
				return '${callee.data.ident.value}()'@(c.allocator)
			}
		}
		.member {
			return '${c.expr_source_snippet(e.data.ident.left)}.${e.data.ident.value}'@(c.allocator)
		}
		else {
			return 'expression'
		}
	}
	return 'expression'
}

// check_ident checks identifier `e` and returns type of its local, top level or prelude declaration.
fn (c &Cat) check_ident(id ast.ExprId, e ast.Expr) types.TypeId {
	name := e.data.ident.value
	if name == w.c_ignore_ident {
		c.error('cannot use `_` as a value'@error, e.pos)
		return 0
	}
	local_idx :: c.find_local(name)
	if local_idx >= 0 {
		return c.fn_ctx.locals[local_idx].tid
	}
	if poly_value := c.poly_value_binding(name) {
		c.fn_ctx.unit.code_ast.set_expr(id, c.comptime_literal(ComptimeValue{kind: .int, int_value: poly_value}, e.pos))
		return c.ts.add_primitive(.untyped_int)
	}
	unit := c.unit_of_scope(e.data.ident.scope_id)
	if sym := c.lookup_top(unit, name) {
		return c.sym_value_type(sym, e.pos)
	}
	if c.is_declaring_ident(unit, name) {
		c.error('dependency cycle: type of `${name}` is dependent on a `\$run` constant that also depends on `${name}`'@error, e.pos)
		return 0
	}
	if c.declare_delayed_ident(unit, name) {
		return c.check_ident(id, e)
	}
	if c.facts.is_module_ident(name, e.data.ident.scope_id) {
		c.error('module `${name}` can not be used as a value'@error, e.pos)
		return 0
	}
	for outer_local in c.fn_ctx.outer_locals {
		if outer_local.ident == name {
			c.error_details('`${name}` is a variable of an enclosing fn, the closure must capture it'@error, e.pos, 'capture it `fn [${name}](...) { ... }`'@(c.allocator))
			return 0
		}
	}
	c.error('undefined identifier `${name}`'@error, e.pos)
	return 0
}

// sym_value_type returns type of top level declaration `sym` used as a value.
fn (c &Cat) sym_value_type(sym Sym, pos w.Pos) types.TypeId {
	match sym.kind {
		.variable {
			c.use_decl(sym)
			return c.type_of_global(sym)
		}
		.function {
			if sym.is_poly {
				c.error('polymorphic function can not be used as a value'@error, pos)
				return 0
			}
			c.use_decl(sym)
			return sym.tid
		}
		.type_decl {
			return sym.tid
		}
	}
}

// check_logical_chain checks the `&&`/`||` operator `id` and the ones nested in its left operands.
fn (c &Cat) check_logical_chain(id ast.ExprId) types.TypeId {
	a := c.fn_ctx.unit.code_ast
	bool_type := c.ts.add_primitive(.bool)
	chain := []ast.ExprId{@allocator: c.allocator}
	node := id
	for a.expr_kind(node) == .infix {
		kind :: a.expr(node).data.infix.operator.kind
		if kind != .and && kind != .or {
			break
		}
		chain << node
		node = a.expr(node).data.infix.left
	}
	left_type := c.check_expr(node, bool_type)
	// NOTE: use loop to avoid stack overflows on long chains
	for i := chain.len - 1; i >= 0; i-- {
		e :: a.expr(chain[i])
		right_type := c.check_expr(e.data.infix.right, bool_type)
		if !c.is_bool(left_type) || !c.is_bool(right_type) {
			bad_type := if !c.is_bool(left_type) { left_type } else { right_type }
			c.error('the operands of `${e.data.infix.operator.lexeme}` must be `bool`, not `${c.type_source_name(bad_type)}`'@error, e.pos)
		}
		left_type = if c.is_untyped(left_type) && c.is_untyped(right_type) { c.ts.add_primitive(.untyped_bool) } else { bool_type }
		if i > 0 {
			c.set_type(chain[i], left_type)
		}
	}
	chain.free()
	return left_type
}

// check_infix checks binary operation `e` and returns its type.
fn (c &Cat) check_infix(id ast.ExprId, e ast.Expr, expected_type types.TypeId) types.TypeId {
	a := c.fn_ctx.unit.code_ast
	infix :: e.data.infix
	operator := infix.operator.kind
	bool_type := c.ts.add_primitive(.bool)
	if operator == .and || operator == .or {
		return c.check_logical_chain(id)
	}
	if operator == .key_in || operator == .not_in {
		left_kind :: a.expr_kind(infix.left)
		if a.expr_kind(infix.right) == .array_init
			&& (left_kind == .ident || left_kind == .member || left_kind == .struct_init || left_kind == .basic_lit)
			&& a.expr(infix.right).data.array_ini.exprs.len > 0 {
			// `x in [a, b]` is `x == a || x == b`, aggregates compare with `cmp.eq`
			chain := ast.c_nothing
			for elem in a.expr(infix.right).data.array_ini.exprs {
				eq_expr :: c.make_expr(ast.Expr{
					kind: .infix
					pos:  e.pos
					data: ast.ExprData{
						infix: ast.InfixData{left: a.copy_expr(infix.left), operator: op_token(.eq, '==', e.pos), right: elem}
					}
				}, 0)
				chain = if chain == ast.c_nothing { eq_expr } else {
					c.make_expr(ast.Expr{
						kind: .infix
						pos:  e.pos
						data: ast.ExprData{infix: ast.InfixData{left: chain, operator: op_token(.or, '||', e.pos), right: eq_expr}}
					}, 0)
				}
			}
			if operator == .not_in {
				chain = c.make_expr(ast.Expr{
					kind: .prefix
					pos:  e.pos
					data: ast.ExprData{prefix: ast.PrefixData{operator: op_token(.not, '!', e.pos), right: chain}}
				}, 0)
			}
			a.set_nil(infix.right) // elements are compared one by one
			a.set_expr(id, a.expr(chain))
			return c.check_expr_kind(id, expected_type)
		}
		if c.fn_ctx.unit.code_ast.expr_kind(infix.right) == .array_init {
			// literal of `x in [a, b]` gets type of `x`
			left_type := c.to_concrete_type(infix.left, c.check_expr(infix.left, 0))
			for elem in c.fn_ctx.unit.code_ast.expr(infix.right).data.array_ini.exprs {
				elem_type := c.check_expr(elem, left_type)
				c.check_value_type(elem, elem_type, left_type, 'array element')
			}
			c.set_type(infix.right, c.ts.add_array(left_type))
			return bool_type
		}
		right_type := c.check_expr(infix.right, 0)
		right_unaliased := c.type_of_unaliased(c.ts.with_refs(right_type, 0))
		if c.ts.kind_of(right_unaliased) == .array && c.is_aggregate(c.type_of_elem(right_unaliased))
			&& c.has_content_eq(c.type_of_elem(right_unaliased)) && c.fn_ctx.unit.key != w.c_cmp_module {
			// aggregates compare by content with `cmp.exists(x, arr)`
			c.require_module(w.c_cmp_module, w.c_cmp_module)
			cmp_ident := c.make_ident(w.c_cmp_module, c.cur_scope(), 0, e.pos)
			callee := c.make_member(cmp_ident, 'exists', c.cur_scope(), 0, e.pos)
			call := c.make_expr(ast.Expr{
				kind: .call
				pos:  e.pos
				data: ast.ExprData{
					call: ast.CallData{left: callee, exprs: c.make_args(infix.left, infix.right), scope_id: c.cur_scope()}
				}
			}, bool_type)
			c.check_expr(call, bool_type)
			c.set_compare_result(id, call, operator == .not_in, e.pos)
			return bool_type
		}
		expected_left := types.TypeId(0)
		match c.ts.kind_of(right_unaliased) {
			.map_type { expected_left = c.ts.get(right_unaliased).data.mp.key_type }
			.array, .fixed_array {
				expected_left = c.type_of_elem(right_unaliased)
				if c.type_kind(expected_left) == .union_type && c.type_ref_count(expected_left) == 0 {
					if _ := c.find_method(expected_left, '==') {} else {
						elem_name :: c.type_source_name(expected_left)
						c.error('`in` on an array of unions needs `fn (a &${elem_name}) == (b &${elem_name}) bool`'@error, e.pos)
					}
				}
			}
			else { c.error_at('the `in` operator is only supported for map (`<key>, <value> in <map>`) and array (`<value> in <array>`) tests'@error, e.pos) }
		}
		left_type := c.check_expr(infix.left, expected_left)
		c.convert_type(infix.left, left_type, expected_left)
		return bool_type
	}
	if operator.is_cmp_operator() {
		if a.expr_kind(infix.left) == .enum_value && a.expr_kind(infix.right) == .enum_value {
			c.error('enum field shorthand `.${a.expr(infix.left).data.ident.value}` requires type context. At least one operand must be a full enum value'@error, e.pos)
			return bool_type
		}
		left_type := c.check_expr(infix.left, 0)
		right_expr := a.expr(infix.right)
		if c.is_integer(left_type) && !c.is_untyped(left_type) && right_expr.kind == .basic_lit
			&& right_expr.data.lit.lit_kind == .float
			&& right_expr.data.lit.value.f64() != f64(i64(right_expr.data.lit.value.f64())) {
			c.error_details('float constant `${right_expr.data.lit.value}` does not compare to `${c.type_source_name(left_type)}`'@error, e.pos, 'an integer only compares to integer constants')
			return bool_type
		}
		right_type := c.check_expr(infix.right, if c.is_untyped(left_type) { types.TypeId(0) } else { left_type })
		if c.is_bool(left_type) && c.is_bool(right_type) && operator != .eq && operator != .ne {
			c.error('`${infix.operator.lexeme}` is not defined for `bool`'@error, e.pos)
			return bool_type
		}
		if c.is_aggregate(left_type) && c.is_aggregate(right_type) {
			return c.rewrite_aggregate_compare(id, e, left_type, right_type)
		}
		if c.is_untyped(left_type) && !c.is_untyped(right_type) {
			c.convert_type(infix.left, left_type, right_type)
		}
		c.check_compare(e, left_type, right_type)
		if c.is_untyped(left_type) && c.is_untyped(right_type) {
			return c.ts.add_primitive(.untyped_bool)
		}
		return bool_type
	}
	return c.check_arith_chain(id, expected_type)
}

// is_arith_operator returns `true` for the operators `check_arith` checks.
fn is_arith_operator(kind token.Kind) bool {
	return kind != .and && kind != .or && kind != .key_in && kind != .not_in && !kind.is_cmp_operator()
}

// check_arith_chain checks nested arithmetic, bitwise or shift operator `id`.
fn (c &Cat) check_arith_chain(id ast.ExprId, expected_type types.TypeId) types.TypeId {
	a := c.fn_ctx.unit.code_ast
	chain := []ast.ExprId{@allocator: c.allocator}
	node := id
	for a.expr_kind(node) == .infix && is_arith_operator(a.expr(node).data.infix.operator.kind) {
		chain << node
		node = a.expr(node).data.infix.left
	}
	// an operator checks its left operand expecting the number type it is expected to be, or nothing
	inner_expected := if c.is_number(expected_type) { expected_type } else { types.TypeId(0) }
	left_type := types.TypeId(0)
	// NOTE: use loop to avoid stack overflows on long chains
	for i := chain.len - 1; i >= 0; i-- {
		left_type = c.check_arith(chain[i], if i == 0 { expected_type } else { inner_expected }, i == chain.len - 1, left_type)
		if i > 0 {
			c.set_type(chain[i], left_type)
		}
	}
	chain.free()
	return left_type
}

// check_arith checks the arithmetic, bitwise or shift operator `id`.
fn (c &Cat) check_arith(id ast.ExprId, expected_type types.TypeId, checks_left bool, checked_left_type types.TypeId) types.TypeId {
	a := c.fn_ctx.unit.code_ast
	e := a.expr(id)
	infix :: e.data.infix
	operator := infix.operator.kind
	if (operator == .plus || operator == .dash || operator == .star || operator == .slash) && c.is_float_literal_expr(id) {
		// constant expression of float literals is exact and should be rounded to the type
		value := c.make_comptime_value_eval(c.fn_ctx.unit, c.cur_scope(), id, false) or { ComptimeValue{} }
		// NaN and infinities have no literal
		if value.kind == .float && value.float_value == value.float_value && value.float_value - value.float_value == 0.0 {
			a.set_expr(id, c.comptime_literal(value, e.pos))
			return c.check_expr_kind(id, expected_type)
		}
	}
	is_shift :: operator == .left_shift || operator == .right_shift || operator == .unsigned_right_shift
	is_expected_number := if is_shift { c.is_integer(expected_type) } else { c.is_number(expected_type) }
	expected_number := if is_expected_number { expected_type } else { types.TypeId(0) }
	if operator == .left_shift && c.is_comptime_for_attributes(infix.left) {
		c.error('cannot modify `attributes` in `\$for`, it is read-only'@error, e.pos)
		return 0
	}
	left_type := if checks_left { c.check_expr(infix.left, expected_number) } else { checked_left_type }
	if operator == .left_shift && c.ts.kind_of(c.type_of_unaliased(c.ts.with_refs(left_type, 0))) == .fixed_array {
		c.error('cannot `<<` (push) to fixed-size array of type `${c.type_source_name(left_type)}`'@error, e.pos)
		return 0
	}
	if operator == .left_shift && c.ts.kind_of(c.type_of_unaliased(c.ts.with_refs(left_type, 0))) == .array {
		left_expr :: a.expr(infix.left)
		if left_expr.kind == .ident {
			local_idx :: c.find_local(left_expr.data.ident.value)
			if local_idx >= 0 && c.fn_ctx.locals[local_idx].is_variadic {
				c.error('cannot `<<` (push) to variadic parameter `${left_expr.data.ident.value}`, variadics are immutable'@error, e.pos)
				return 0
			}
		}
		c.check_modify(infix.left, e.pos)
		elem_type := c.type_of_elem(c.type_of_unaliased(c.ts.with_refs(left_type, 0)))
		right_type := c.check_expr(infix.right, elem_type)
		if right_type > 0 && !c.can_assign(right_type, elem_type) && !c.is_fn_type_call(infix.right) {
			c.error('cannot push a value of type `${c.type_source_name(c.type_of_default(right_type))}` to an array of `${c.type_source_name(elem_type)}`'@error, e.pos)
			return 0
		}
		c.check_push_value(infix.right, right_type, elem_type)
		return 0
	}
	right_type := c.check_expr(infix.right, if is_shift || c.is_untyped(left_type) { types.TypeId(0) } else { left_type })
	if c.is_string(left_type) || c.is_string(right_type) {
		if operator == .plus {
			c.error('string concatenation with `+` is not allowed. Use string interpolation instead via `"\${x}\${y}"`'@error, e.pos)
		} else {
			c.error('operator `${infix.operator.lexeme}` is not defined for strings'@error, e.pos)
		}
		return c.ts.tid_string()
	}
	if c.type_ref_count(left_type) > 0 && (operator == .plus || operator == .dash) && c.is_integer(right_type) {
		c.to_concrete_type(infix.right, right_type)
		return left_type
	}
	if !c.is_number(left_type) || !c.is_number(right_type) {
		bad_type := if !c.is_number(left_type) { left_type } else { right_type }
		c.error('operator `${infix.operator.lexeme}` is not defined for `${c.type_source_name(bad_type)}`'@error, e.pos)
		return left_type
	}
	if (operator == .slash || operator == .mod) && c.is_integer(left_type) && c.is_integer(right_type)
		&& c.is_zero_int_literal(infix.right) {
		c.error('division by zero'@error, a.expr(infix.right).pos)
		return left_type
	}
	if is_shift {
		c.to_concrete_type(infix.right, right_type)
		return left_type
	}
	if c.is_untyped(left_type) && c.is_untyped(right_type) {
		left_prim :: c.type_prim(left_type)
		right_prim :: c.type_prim(right_type)
		if left_prim == .untyped_float || right_prim == .untyped_float {
			// a constant expression of floats is exact, it is rounded once to the type it gets
			value := c.make_comptime_value_eval(c.fn_ctx.unit, c.cur_scope(), id, false) or { ComptimeValue{} }
			if value.kind == .float && value.float_value == value.float_value && value.float_value - value.float_value == 0.0 {
				a.set_expr(id, c.comptime_literal(value, e.pos))
			}
			return c.ts.add_primitive(.untyped_float)
		}
		return left_type
	}
	if c.is_untyped(left_type) {
		c.convert_type(infix.left, left_type, right_type)
		return right_type
	}
	if c.is_untyped(right_type) {
		c.convert_type(infix.right, right_type, left_type)
		return left_type
	}
	if c.is_float(right_type) && !c.is_float(left_type) {
		// `int + f32` is a float
		return right_type
	}
	return left_type
}

// is_float_literal_expr returns `true` for arithmetic of number literals with at least one float literal.
fn (c &Cat) is_float_literal_expr(id ast.ExprId) bool {
	a := c.fn_ctx.unit.code_ast
	e :: a.expr(id)
	match e.kind {
		.basic_lit {
			return e.data.lit.lit_kind == .float
		}
		.group {
			return c.is_float_literal_expr(e.data.group.left)
		}
		.infix {
			operator := e.data.infix.operator.kind
			if operator != .plus && operator != .dash && operator != .star && operator != .slash {
				return false
			}
			is_left_number :: c.is_float_literal_expr(e.data.infix.left) || c.is_int_literal(e.data.infix.left)
			is_right_number := c.is_float_literal_expr(e.data.infix.right) || c.is_int_literal(e.data.infix.right)
			return is_left_number && is_right_number && (c.is_float_literal_expr(e.data.infix.left) || c.is_float_literal_expr(e.data.infix.right))
		}
		else {
			return false
		}
	}
}

// is_int_literal returns `true` for an integer literal.
fn (c &Cat) is_int_literal(id ast.ExprId) bool {
	e := c.fn_ctx.unit.code_ast.expr(id)
	return e.kind == .basic_lit && e.data.lit.lit_kind == .integer
}

// is_zero_int_literal returns `true` if `id` is an integer literal of value `0`, in parentheses or not.
fn (c &Cat) is_zero_int_literal(id ast.ExprId) bool {
	a := c.fn_ctx.unit.code_ast
	inner := id
	for a.expr_kind(inner) == .group {
		inner = a.expr(inner).data.group.left
	}
	if !c.is_int_literal(inner) {
		return false
	}
	parsed :: w.parse_integer_literal(a.expr(inner).data.lit.value, c.allocator) or { return false }
	return parsed.magnitude == 0
}

// has_same_fields returns `true` if structs `left` and `right` have same fields.
fn (c &Cat) has_same_fields(left types.TypeId, right types.TypeId) bool {
	left_struct :: c.ts.get(c.type_of_unaliased(left))
	right_struct :: c.ts.get(c.type_of_unaliased(right))
	if left_struct.kind != .struct_type || right_struct.kind != .struct_type
		|| left_struct.data.st.fields.len != right_struct.data.st.fields.len {
		return false
	}
	for i, field in left_struct.data.st.fields {
		other_field :: right_struct.data.st.fields[i]
		if field.ident != other_field.ident || !c.is_same_type(field.tid, other_field.tid) {
			return false
		}
	}
	return true
}

// check_prefix checks unary operation `e` and returns its type.
fn (c &Cat) check_prefix(id ast.ExprId, e ast.Expr, expected_type types.TypeId) types.TypeId {
	a := c.fn_ctx.unit.code_ast
	prefix :: e.data.prefix
	match prefix.operator.kind {
		.amp {
			inner_expected_type := if c.type_ref_count(expected_type) > 0 { c.ts.with_refs(expected_type, c.type_ref_count(expected_type) - 1) } else { types.TypeId(0) }
			is_generated :: c.type_of(id) > 0
			right_kind := a.expr_kind(prefix.right)
			if right_kind == .prefix && !is_generated {
				mut_inner := prefix.right
				for a.expr_kind(mut_inner) == .prefix && a.expr(mut_inner).data.prefix.operator.kind == .amp {
					mut_inner = a.expr(mut_inner).data.prefix.right
				}
				if a.expr_kind(mut_inner) == .struct_init {
					inner_pos := a.expr(prefix.right).pos
					struct_init_expr :: a.expr(mut_inner)
					c.error('only a single `&` is allowed before a type literal'@error, inner_pos.with_len(struct_init_expr.pos.index + int(struct_init_expr.data.struct_ini.value.len) - inner_pos.index))
					return 0
				}
			}
			if right_kind == .struct_init {
				c.heap_init_literal = prefix.right
			}
			operand_type := c.check_expr(prefix.right, inner_expected_type)
			if !is_generated && right_kind == .struct_init && c.type_ref_count(operand_type) == 0 {
				unaliased_kind :: c.ts.kind_of(c.type_of_unaliased(operand_type))
				if c.ts.kind_of(operand_type) == .alias_type && (unaliased_kind == .array || unaliased_kind == .map_type) {
					c.error_details('can not heap allocate `${c.type_source_name(operand_type)}`, an alias of `${c.type_source_name(c.type_of_unaliased(operand_type))}`. Use `${c.type_source_name(operand_type)}{...}` instead'@error, e.pos, 'array and map values already keep their elements on the heap')
				}
			} else if !is_generated && right_kind != .ident && right_kind != .member && right_kind != .index
				&& right_kind != .prefix && right_kind != .group && right_kind != .array_init && right_kind != .map_init {
				c.error('address-of operator `&` requires a variable, field or element operand. Use e.g. `&var`, `&s.field` or `&a[i]`'@error, e.pos)
			} else if !is_generated && right_kind == .member
				&& a.expr_kind(a.expr(prefix.right).data.ident.left) == .struct_init {
				c.error('address-of operator `&` requires a variable, field or element operand. Use e.g. `&var`, `&s.field` or `&a[i]`'@error, e.pos.with_len(a.expr(prefix.right).pos.index - e.pos.index + 1))
			}
			if !is_generated && c.is_array_or_map_value(operand_type) {
				param :: c.read_only_param_of(prefix.right)
				if param != '' {
					c.error('cannot take `&` of an array or map of read-only parameter `${param}`, take it by `&`'@error, e.pos)
				}
			}
			operand_type = c.to_concrete_type(prefix.right, operand_type)
			return c.ts.with_refs(operand_type, c.type_ref_count(operand_type) + 1)
		}
		.star {
			operand_type := c.type_of_unaliased(c.check_expr(prefix.right, 0))
			if c.type_ref_count(operand_type) == 0 {
				c.error('cannot dereference a value of type `${c.type_source_name(operand_type)}`, it is not a reference'@error, e.pos)
				return 0
			}
			return c.ts.with_refs(operand_type, c.type_ref_count(operand_type) - 1)
		}
		.not {
			operand_type := c.check_expr(prefix.right, c.ts.add_primitive(.bool))
			if !c.is_bool(operand_type) {
				c.error('the operand of `!` must be a `bool`, not `${c.type_source_name(operand_type)}`'@error, e.pos)
			}
			return operand_type
		}
		.dash {
			// a negated literal like `i8(-128)` is checked as a whole
			lit_operand :: a.expr_kind(prefix.right) == .basic_lit
			operand_type := c.check_expr(prefix.right, if c.is_number(expected_type) && !lit_operand { expected_type } else { types.TypeId(0) })
			if !c.is_number(operand_type) {
				c.error('the operand of `-` must be a number, not `${c.type_source_name(operand_type)}`'@error, e.pos)
			}
			if lit_operand && c.is_untyped(operand_type) && c.is_number(expected_type) && c.type_ref_count(expected_type) == 0
				&& !c.is_untyped(expected_type) {
				c.set_type(id, operand_type)
				c.convert_type(id, operand_type, expected_type)
				return expected_type
			}
			return operand_type
		}
		.bit_not {
			operand_type := c.check_expr(prefix.right, if c.is_integer(expected_type) { expected_type } else { types.TypeId(0) })
			if !c.is_integer(operand_type) {
				c.error('the operand of `~` must be an integer, not `${c.type_source_name(operand_type)}`'@error, e.pos)
			}
			return operand_type
		}
		.arrow {
			c.error('unexpected channel receive'@error, e.pos)
			return 0
		}
		else {
			return c.check_expr(prefix.right, expected_type)
		}
	}
}

// check_assign checks `left = right`.
fn (c &Cat) check_assign(id ast.ExprId, e ast.Expr) {
	a := c.fn_ctx.unit.code_ast
	infix :: e.data.infix
	left_expr := a.expr(infix.left)
	if left_expr.kind == .ident && left_expr.data.ident.value == w.c_ignore_ident {
		c.set_type(infix.left, 0)
		ignored_type := c.check_expr(infix.right, 0)
		c.to_concrete_type(infix.right, ignored_type)
		return
	}
	left_type := c.check_expr(infix.left, 0)
	c.check_assign_target(infix.left, e.pos)
	right_type := c.check_expr(infix.right, left_type)
	// `p[i] = x` through a pointer takes any integer, like in C
	target_expr :: a.expr(infix.left)
	c.is_ptr_elem_target = target_expr.kind == .index && c.unaliased_ref_count(c.type_of(target_expr.data.index.left)) > 0
	container_kind :: if target_expr.kind == .index { c.type_kind(c.type_of(target_expr.data.index.left)) } else { .void_type }
	if target_expr.kind == .index && !c.is_ptr_elem_target && (container_kind == .array || container_kind == .fixed_array)
		&& !c.can_assign(right_type, left_type) && c.check_has_value(infix.right, right_type) {
		c.error('cannot assign value of type `${c.type_source_name(c.type_of_default(right_type))}` to array element of type `${c.type_source_name(left_type)}`'@error, e.pos)
		return
	}
	c.check_assign_value(infix.right, right_type, left_type)
	c.is_ptr_elem_target = false
}

// is_comptime_for_attributes returns `true` for `f.attributes` of a `$for` item `f`.
fn (c &Cat) is_comptime_for_attributes(id ast.ExprId) bool {
	a := c.fn_ctx.unit.code_ast
	e :: a.expr(id)
	if e.kind != .member || e.data.ident.value != 'attributes' || c.comptime_for_items.len == 0 {
		return false
	}
	left_expr :: a.expr(e.data.ident.left)
	if left_expr.kind != .ident {
		return false
	}
	_ := c.comptime_for_item(left_expr.data.ident.value) or { return false }
	return true
}

// const_ident_of returns name of `::` constant that value `id` is or is part of, or `''`.
fn (c &Cat) const_ident_of(id ast.ExprId) string {
	a := c.fn_ctx.unit.code_ast
	e :: a.expr(id)
	match e.kind {
		.ident {
			name := e.data.ident.value
			local_idx :: c.find_local(name)
			if local_idx >= 0 {
				return if c.fn_ctx.locals[local_idx].is_const { name } else { '' }
			}
			if sym := c.lookup_top(c.unit_of_scope(e.data.ident.scope_id), name) {
				if sym.kind == .variable && sym.is_const && !c.is_foreign_var(sym) {
					return name
				}
			}
			return ''
		}
		.member {
			left_expr :: a.expr(e.data.ident.left)
			if left_expr.kind == .ident && c.find_local(left_expr.data.ident.value) < 0
				&& !c.is_top_var(c.unit_of_scope(left_expr.data.ident.scope_id), left_expr.data.ident.value) {
				if key := c.facts.module_key_of(left_expr.data.ident.value, left_expr.data.ident.scope_id) {
					module_unit :: c.units[c.unit_index_by_key[key]]
					if e.data.ident.value in module_unit.syms {
						sym := module_unit.syms[e.data.ident.value]
						if sym.kind == .variable && sym.is_const {
							return '${left_expr.data.ident.value}.${e.data.ident.value}'@(c.allocator)
						}
					}
					return ''
				}
			}
			if c.type_ref_count(c.type_of(e.data.ident.left)) > 0 {
				return ''
			}
			return c.const_ident_of(e.data.ident.left)
		}
		.index {
			return c.const_ident_of(e.data.index.left)
		}
		else {
			return ''
		}
	}
}

// is_untyped_const returns `true` if `id` is built only from number and rune literals, like `1`, `-1` or
// `(1 << 40) - 1`.
fn (c &Cat) is_untyped_const(id ast.ExprId) bool {
	a := c.fn_ctx.unit.code_ast
	e :: a.expr(id)
	return match e.kind {
		.basic_lit { e.data.lit.lit_kind in [.integer, .float, .rune] }
		.prefix { c.is_untyped_const(e.data.prefix.right) }
		.infix { c.is_untyped_const(e.data.infix.left) && c.is_untyped_const(e.data.infix.right) }
		.group { c.is_untyped_const(e.data.group.left) }
		else { false }
	}
}

// check_cast checks cast `T(x)` and returns type `T`.
fn (c &Cat) check_cast(id ast.ExprId, e ast.Expr) types.TypeId {
	a := c.fn_ctx.unit.code_ast
	cast := e.data.group
	target := c.type_resolve(cast.tid, c.cur_scope(), e.pos)
	a.expr_ref(id).data.group.tid = target
	left_kind :: a.expr_kind(cast.left)
	// an untyped constant gets target type, other values are checked as they are and converted
	inner_expected_type := if c.is_untyped_const(cast.left) && c.is_number(target) && c.type_ref_count(target) == 0 { target } else { types.TypeId(0) }
	inner_lit := if left_kind == .prefix && a.expr_kind(a.expr(cast.left).data.prefix.right) == .basic_lit {
		a.expr(cast.left).data.prefix.right
	} else {
		cast.left
	}
	if a.expr_kind(inner_lit) == .basic_lit {
		// a constant that does not fit is reported on the whole cast
		type_len :: int(c.type_source_name(target).len) + (if inner_lit != cast.left { 1 } else { 0 })
		c.overflow_pos = w.Pos{
			...e.pos
			index: e.pos.index - type_len
			col:   e.pos.col - type_len
			len:   type_len + int(a.expr(inner_lit).data.lit.value.len) + 2
		}
		if inner_lit != cast.left {
			c.overflow_pos.index++
			c.overflow_pos.col++
		}
	}
	value_type := c.check_expr(cast.left, inner_expected_type)
	c.overflow_pos = w.Pos{}
	left_expr := a.expr(cast.left)
	if c.type_kind(target) == .enum_type && left_expr.kind == .basic_lit && left_expr.data.lit.lit_kind == .integer {
		enum_type := c.type_of_unaliased(target)
		c.type_resolve_enum(enum_type)
		value :: left_expr.data.lit.value.i64()
		found := false
		for field in c.ts.get(enum_type).data.en.enum_fields {
			if field.value == value {
				found = true
			}
		}
		if !found {
			c.error('`${left_expr.data.lit.value}` is not a valid value for enum `${c.type_source_name(target)}`'@error, e.pos)
		}
	}
	if cast.is_generated {
		return target
	}
	target_kind :: c.type_kind(target)
	if c.unaliased_ref_count(target) == 0
		&& (target_kind == .struct_type || target_kind == .union_type || target_kind == .string_type || target_kind == .array || target_kind == .map_type) {
		kind :: match target_kind {
			.union_type { 'union' }
			.string_type { 'string' }
			.array { 'array' }
			.map_type { 'map' }
			else { 'struct' }
		}
		target_name := c.type_source_name(target)
		target_pos := w.Pos{
			...e.pos
			index: e.pos.index - int(target_name.len)
			col:   e.pos.col - int(target_name.len)
			len:   int(target_name.len)
		}
		c.error_details('`${target_name}(...)` is not a cast, `${target_name}` is a ${kind} type'@error, target_pos, 'use `&${target_name}(<ptr>)` to reinterpret a pointer, or `${target_name}{...}` to construct a value'@(c.allocator))
		return target
	}
	if target_kind == .fn_type && c.type_kind(value_type) == .fn_type && c.type_ref_count(value_type) == 0 {
		is_c_target :: c.ts.get(c.type_of_unaliased(target)).data.fnt.is_c_abi
		if is_c_target != c.ts.get(c.type_of_unaliased(value_type)).data.fnt.is_c_abi {
			target_name :: c.type_source_name(target)
			if is_c_target {
				c.error_details('`${target_name}(...)` used on a W function. `${target_name}` is a `@[${w.c_attr_c_abi}]` function type'@error, e.pos, 'W functions are passed an implicit `${w.c_builtin_context_ident}` but `${target_name}(&void(<W fn>))` is declared a C callable function via `@[c_abi]`\nC functions does not have support for W\'s `${w.c_builtin_context_ident}`'@(c.allocator))
			} else {
				c.error('a `@[${w.c_attr_c_abi}]` function can not be cast to W function type `${target_name}`'@error, e.pos)
			}
			return target
		}
	}
	if c.type_ref_count(target) > 0 && c.type_prim(c.ts.with_refs(target, 0)) == .bool {
		target_name :: c.type_source_name(target)
		c.error('cast to `${target_name}` is not allowed. Use `x != 0` instead'@error, w.Pos{
			...e.pos
			index: e.pos.index - int(target_name.len)
			col:   e.pos.col - int(target_name.len)
		})
		return target
	}
	if c.type_prim(target) == .bool && !c.is_bool(value_type) {
		c.error('cast to `bool` is not allowed. Use `x != 0` instead'@error, e.pos)
	} else if c.is_bool(value_type) && c.type_prim(target) != .bool {
		c.error('cast from `bool` to `${c.type_source_name(target)}` is not allowed. Use `if x { 1 } else { 0 }` instead'@error, e.pos)
	}
	if c.is_untyped(value_type) {
		if c.type_ref_count(target) == 0 && c.type_prim(target) != .unknown {
			c.convert_type(cast.left, value_type, target)
		} else {
			c.to_concrete_type(cast.left, value_type)
		}
	}
	return target
}

// check_enum_value checks enum shorthand `.field` against `expected_type` and returns the enum type.
fn (c &Cat) check_enum_value(id ast.ExprId, e ast.Expr, expected_type types.TypeId) types.TypeId {
	enum_type := c.type_of_unaliased(c.ts.with_refs(expected_type, 0))
	if enum_type <= 0 || c.ts.kind_of(enum_type) != .enum_type {
		c.error('enum field shorthand `.${e.data.ident.value}` requires type context, use `Enum.${e.data.ident.value}`'@error, e.pos)
		return 0
	}
	if !c.ts.has_field(enum_type, e.data.ident.value) {
		c.error('enum `${c.type_enum_name(enum_type)}` has no field `.${e.data.ident.value}`'@error, e.pos)
	}
	return enum_type
}

// check_if_expr checks `if` or `match` expression `id`, `is_value` if its value is used, and returns its type.
fn (c &Cat) check_if_expr(id ast.ExprId, expected_type types.TypeId, is_value bool) types.TypeId {
	a := c.fn_ctx.unit.code_ast
	e :: a.expr(id)
	if_data := e.data.if
	bool_type := c.ts.add_primitive(.bool)
	if is_value != if_data.is_expr {
		a.expr_ref(id).data.if.is_expr = is_value
	}
	if if_data.match_expr != ast.c_nothing {
		match_type := c.check_expr(if_data.match_expr, 0)
		c.check_match_conds(id, match_type)
	}
	if is_value && if_data.else_id == ast.c_nothing && if_data.match_expr == ast.c_nothing {
		c.error('`if` expression must have an `else` branch'@error, e.pos)
		return 0
	}
	mark := c.fn_ctx.locals.len
	if if_data.unwrap_ident != '' && a.expr_kind(if_data.cond) == .index {
		// `v` of `if v := m[k] {` is the value if map `m` contains key `k`
		value_type := c.check_expr(if_data.cond, 0)
		c.declare_local(if_data.unwrap_ident, value_type, a.stmt(if_data.body).data.block.scope_id, e.pos, false, .variable)
	} else if if_data.unwrap_ident != '' {
		cond_type := c.check_expr(if_data.cond, 0)
		if c.ts.kind_of(cond_type) == .result {
			c.error_details('`if ${if_data.unwrap_ident} := <call> { }` can only be used with an option (`?`)'@error, e.pos, 'a result (`!`) must be handled with `or { }` or propagated with `!`')
		} else if !c.is_option_or_result(cond_type) {
			c.error('`if ${if_data.unwrap_ident} := <expr> { }` requires a call returning an option (`?`)'@error, e.pos)
		}
		c.declare_local(if_data.unwrap_ident, c.type_of_option_value(cond_type), a.stmt(if_data.body).data.block.scope_id, e.pos, false, .variable)
	} else if if_data.match_expr == ast.c_nothing {
		cond_expr :: a.expr(if_data.cond)
		if cond_expr.kind == .infix
			&& (c.is_heap_literal(cond_expr.data.infix.left) || c.is_heap_literal(cond_expr.data.infix.right)) {
			c.amp_on_literal_error(a.expr(if c.is_heap_literal(cond_expr.data.infix.left) { cond_expr.data.infix.left } else { cond_expr.data.infix.right }).pos)
			return 0
		}
		cond_kind :: a.expr_kind(if_data.cond)
		cond_type := c.check_expr(if_data.cond, if cond_kind == .group || cond_kind == .if_expr { types.TypeId(0) } else { bool_type })
		if !c.is_bool(cond_type) {
			c.error('the `if` condition must be a `bool`, not `${c.type_source_name(cond_type)}`'@error, a.expr(if_data.cond).pos)
		}
	}
	result := c.check_branch(if_data.body, expected_type, is_value, e.pos)
	c.fn_ctx.locals.trim(int(mark))
	if is_value && expected_type <= 0 && result > 0 && !c.is_untyped(result) {
		expected_type = result
	}
	for else_if in if_data.elseif {
		for prelude_sid in else_if.prelude {
			c.check_stmt(prelude_sid)
		}
		if if_data.match_expr == ast.c_nothing {
			cond_type := c.check_expr(else_if.cond, bool_type)
			if !c.is_bool(cond_type) {
				c.error('the `if` condition must be a `bool`, not `${c.type_source_name(cond_type)}`'@error, a.expr(else_if.cond).pos)
			}
		}
		branch_type := c.check_branch(else_if.body, expected_type, is_value, e.pos)
		if result <= 0 {
			result = branch_type
		}
	}
	if if_data.else_id != ast.c_nothing {
		branch_type :: c.check_branch(if_data.else_id, expected_type, is_value, e.pos)
		if result <= 0 {
			result = branch_type
		}
	} else if if_data.match_expr != ast.c_nothing && c.type_kind(c.type_of(if_data.match_expr)) == .enum_type {
		c.check_exhaustive(id, c.type_of_unaliased(c.type_of(if_data.match_expr)))
	} else if if_data.match_expr != ast.c_nothing {
		c.error('`match` statement must be exhaustive; add an `else` branch'@error, e.pos)
	}
	if !is_value {
		return 0
	}
	if expected_type > 0 {
		return expected_type
	}
	return result
}

// check_branch checks block `sid` of an `if` branch and returns type of its last expression.
fn (c &Cat) check_branch(sid ast.StmtId, expected_type types.TypeId, is_value bool, if_pos w.Pos) types.TypeId {
	a := c.fn_ctx.unit.code_ast
	st := a.stmt(sid)
	if is_value && st.kind == .block {
		body := st.data.block.body
		if body.len == 0 {
			c.error('`if` expression branch must not be empty'@error, if_pos)
			return 0
		}
		last := a.stmt(body[body.len - 1])
		last_kind := last.kind
		is_fn_value :: last_kind == .decl && last.data.decl.value != ast.c_nothing && a.expr_kind(last.data.decl.value) == .fn_expr
		if last_kind != .expr_stmt && last_kind != .return_stmt && last_kind != .break_stmt && last_kind != .continue_stmt
			&& last_kind != .comptime_stmt && !is_fn_value {
			c.error('`if` expression branch must end with an expression that produces a value'@error, if_pos)
			return 0
		}
	}
	if !is_value || st.kind != .block || st.data.block.body.len == 0 {
		c.check_block(sid)
		return 0
	}
	mark := c.fn_ctx.locals.len
	body :: st.data.block.body
	for i, body_sid in body {
		if i == int(body.len) - 1 && a.stmt_kind(body_sid) == .expr_stmt {
			value_id := a.stmt(body_sid).data.es.expr
			if a.expr_kind(value_id) == .if_expr {
				value_type := c.check_if_expr(value_id, expected_type, true)
				c.set_type(value_id, value_type)
				c.fn_ctx.locals.trim(int(mark))
				return value_type
			}
			value_expr := a.expr(value_id)
			if c.is_option_or_result(expected_type)
				&& ((value_expr.kind == .nil_lit && value_expr.is_none) || a.is_error_call(value_expr)) {
				c.check_expr(value_id, 0)
				c.fn_ctx.locals.trim(int(mark))
				return expected_type
			}
			value_expected_type := c.type_of_option_value(expected_type)
			if c.is_untyped(value_expected_type) {
				value_expected_type = 0
			}
			value_type := c.check_expr(value_id, value_expected_type)
			if value_expected_type > 0 {
				c.check_value_type(value_id, value_type, value_expected_type, '')
				value_type = expected_type
			}
			c.fn_ctx.locals.trim(int(mark))
			return value_type
		}
		c.check_stmt(body_sid)
	}
	c.fn_ctx.locals.trim(int(mark))
	return 0
}

// check_match_conds checks arm values of `match` expression `id` against subject type `subject_type`.
fn (c &Cat) check_match_conds(id ast.ExprId, subject_type types.TypeId) {
	a := c.fn_ctx.unit.code_ast
	if_data :: a.expr(id).data.if
	c.check_match_cond(if_data.cond, if_data.match_expr, subject_type)
	for else_if in if_data.elseif {
		c.check_match_cond(else_if.cond, if_data.match_expr, subject_type)
	}
}

// check_match_cond checks arm condition `id`, a `subject == v` chained with `||`, against an already
// checked `subject` of type `subject_type`.
fn (c &Cat) check_match_cond(id ast.ExprId, subject ast.ExprId, subject_type types.TypeId) {
	if id == ast.c_nothing {
		return
	}
	a := c.fn_ctx.unit.code_ast
	e := a.expr(id)
	bool_type := c.ts.add_primitive(.bool)
	if e.kind == .infix && e.data.infix.operator.kind == .or {
		c.check_match_cond(e.data.infix.left, subject, subject_type)
		c.check_match_cond(e.data.infix.right, subject, subject_type)
		c.set_type(id, bool_type)
		return
	}
	if e.kind == .infix {
		value_type := c.check_expr(e.data.infix.right, subject_type)
		if c.is_aggregate(subject_type) && c.is_aggregate(value_type) {
			c.rewrite_aggregate_compare(id, e, subject_type, value_type)
			c.set_type(id, bool_type)
			return
		}
		if c.is_untyped(value_type) {
			c.convert_type(e.data.infix.right, value_type, subject_type)
		} else {
			c.check_compare(e, subject_type, value_type)
		}
		if e.data.infix.left != subject && c.type_of(e.data.infix.left) == 0 {
			// arm compares a copy of subject, check it to set types of its inner expressions
			c.check_expr(e.data.infix.left, 0)
		}
		c.set_type(e.data.infix.left, subject_type)
		c.set_type(id, bool_type)
		return
	}
	c.check_expr(id, bool_type)
}

// collect_arms adds enum fields tested by arm condition `id`, like `subject == .x || ...`, to `tested_fields`.
fn (c &Cat) collect_arms(id ast.ExprId, tested_fields &#[string]bool) {
	if id == ast.c_nothing {
		return
	}
	a := c.fn_ctx.unit.code_ast
	e :: a.expr(id)
	if e.kind != .infix {
		return
	}
	if e.data.infix.operator.kind == .or {
		c.collect_arms(e.data.infix.left, tested_fields)
		c.collect_arms(e.data.infix.right, tested_fields)
		return
	}
	right_expr :: a.expr(e.data.infix.right)
	if right_expr.kind == .enum_value || right_expr.kind == .member {
		tested_fields[right_expr.data.ident.value] = true
	}
}

// is_aggregate returns `true` if `==` compares values of `tid` by content, like structs, unions, arrays and maps.
fn (c &Cat) is_aggregate(tid types.TypeId) bool {
	if tid <= 0 || c.type_ref_count(tid) > 0 || c.is_string(tid) {
		return false
	}
	kind :: c.type_kind(tid)
	return kind == .struct_type || kind == .union_type || kind == .array || kind == .fixed_array || kind == .map_type
}

// has_content_eq returns `true` if aggregate `tid` compares by content: a union only with its own `==`.
fn (c &Cat) has_content_eq(tid types.TypeId) bool {
	if c.type_kind(tid) != .union_type {
		return true
	}
	if _ := c.find_method(tid, '==') {
		return true
	}
	return false
}

// rewrite_aggregate_compare rewrites comparison `e` of aggregates to a call of user operator method or `cmp.eq`,
// and returns `bool`.
fn (c &Cat) rewrite_aggregate_compare(id ast.ExprId, e ast.Expr, left_type types.TypeId, right_type types.TypeId) types.TypeId {
	unit :: c.fn_ctx.unit
	a :: unit.code_ast
	infix :: e.data.infix
	operator := infix.operator.lexeme
	bool_type := c.ts.add_primitive(.bool)
	if !c.is_same_type(c.type_of_unaliased(left_type), c.type_of_unaliased(right_type)) {
		c.compare_error(left_type, right_type, e)
		return bool_type
	}
	left_name :: c.type_name(c.ts.with_refs(left_type, 0))
	negate := false
	method_name := operator
	if _ := c.find_method(left_type, operator) {} else if operator == '!=' {
		if _ := c.find_method(left_type, '==') {
			method_name = '=='
			negate = true
		}
	}
	if method_sym := c.find_method(left_type, method_name) {
		// call user operator method like `a.==(b)`
		callee := c.make_member(infix.left, method_name, c.cur_scope(), method_sym.tid, e.pos)
		arg := infix.right
		if method_fn := c.type_fn_data(method_sym.tid) {
			if method_fn.params.len > 1 {
				arg = c.adapt_refs(infix.right, right_type, c.type_ref_count(method_fn.params[1].tid))
			}
		}
		call := c.make_expr(ast.Expr{
			kind: .call
			pos:  e.pos
			data: ast.ExprData{call: ast.CallData{left: callee, exprs: c.make_args(arg), scope_id: c.cur_scope()}}
		}, bool_type)
		c.check_expr(call, bool_type)
		c.set_compare_result(id, call, negate, e.pos)
		return bool_type
	}
	if operator != '==' && operator != '!=' {
		c.error('`${operator}` is not defined for `${left_name}`, define `fn (a &${left_name}) ${operator} (b &${left_name}) bool`'@error, e.pos)
		return bool_type
	}
	if c.type_kind(left_type) == .union_type {
		c.error('`==` is not defined for unions, define `fn (a &${left_name}) == (b &${left_name}) bool`'@error, e.pos)
		return bool_type
	}
	if unit.key == w.c_cmp_module {
		return bool_type
	}
	c.require_module(w.c_cmp_module, w.c_cmp_module)
	cmp_ident := c.make_ident(w.c_cmp_module, c.cur_scope(), 0, e.pos)
	callee := c.make_member(cmp_ident, w.c_cmp_eq_fn, c.cur_scope(), 0, e.pos)
	call := c.make_expr(ast.Expr{
		kind: .call
		pos:  e.pos
		data: ast.ExprData{
			call: ast.CallData{left: callee, exprs: c.make_args(infix.left, infix.right), scope_id: c.cur_scope()}
		}
	}, bool_type)
	c.check_expr(call, bool_type)
	c.set_compare_result(id, call, operator == '!=', e.pos)
	c.rewrite_state.is_cmp_rewritten = true
	return bool_type
}

// set_compare_result replaces `id` with comparison call `call`, negated if `negate`.
fn (c &Cat) set_compare_result(id ast.ExprId, call ast.ExprId, negate bool, pos w.Pos) {
	a := c.fn_ctx.unit.code_ast
	if negate {
		a.set_expr(id, ast.Expr{
			kind: .prefix
			pos:  pos
			data: ast.ExprData{prefix: ast.PrefixData{operator: op_token(.not, '!', pos), right: call}}
		})
		return
	}
	a.set_expr(id, a.expr(call))
	// the call node lives on as `id`
}

// is_foreign_var returns `true` if `sym` is a `$foreign` variable.
fn (c &Cat) is_foreign_var(sym Sym) bool {
	if sym.kind != .variable {
		return false
	}
	a := sym.unit.code_ast
	return a.stmt(sym.stmt).data.decl.foreign_lib != ''
}

// wide_literal_type returns `i64` or `u64` for integer literal `id`, or its negation, that does not fit `int`,
// or `none`.
fn (c &Cat) wide_literal_type(id ast.ExprId) ?types.TypeId {
	a := c.fn_ctx.unit.code_ast
	e := a.expr(id)
	negative := false
	lit := e
	if e.kind == .prefix && e.data.prefix.operator.kind == .dash && a.expr_kind(e.data.prefix.right) == .basic_lit {
		negative = true
		lit = a.expr(e.data.prefix.right)
	}
	if lit.kind != .basic_lit || lit.data.lit.lit_kind != .integer {
		return none
	}
	parsed :: w.parse_integer_literal(lit.data.lit.value, c.allocator) or { return none }
	value := if negative { -parsed.signed } else { parsed.signed }
	if types.Prim.int.integer_fits(value, parsed.magnitude, negative != parsed.negative) {
		return none
	}
	if types.Prim.i64.integer_fits(value, parsed.magnitude, negative != parsed.negative) {
		return c.ts.add_primitive(.i64)
	}
	return c.ts.add_primitive(.u64)
}
