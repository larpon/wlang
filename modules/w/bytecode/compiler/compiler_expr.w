// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.bytecode
$import w.bytecode.vm
$import w.facts
$import w.token
$import w.types

// parse_integer_literal returns `s` as `bc.Value` of type `target`.
// NOTE: `s` may contain leading `-` for negative values...
fn parse_integer_literal(m &vm.Memory, s string, target types.Prim) bytecode.Value {
	parsed :: w.parse_integer_literal(s, context.@allocator) or { return m.make_value(int(0)) }
	u := parsed.magnitude
	negative :: parsed.negative
	signed := if negative { -i64(u) } else { i64(u) }
	match target {
		.i8 { return m.make_value(i8(signed)) }
		.i16 { return m.make_value(i16(signed)) }
		.i32 { return m.make_value(i32(signed)) }
		.int { return m.make_value(int(signed)) }
		.i64 { return m.make_value(signed) }
		.isize { return m.make_value(isize(signed)) }
		.u8 { return m.make_value(u8(u)) }
		.u16 { return m.make_value(u16(u)) }
		.u32 { return m.make_value(u32(u)) }
		.u64 { return m.make_value(u) }
		.usize { return m.make_value(usize(u)) }
		else {}
	}
	if negative {
		if u <= u64(types.c_i32_max) + 1 {
			return m.make_value(int(-i64(u)))
		}
		return m.make_value(-i64(u))
	}
	if u <= u64(types.c_i32_max) {
		return m.make_value(int(u))
	}
	if u <= types.c_u32_max {
		return m.make_value(u32(u))
	}
	if u <= u64(types.c_i64_max) {
		return m.make_value(i64(u))
	}
	return m.make_value(u)
}

// parse_rune_literal parses a rune literal into a single Unicode codepoint (`rune` in V).
// TODO: collect supported escapes some also used in `parser/utils.v:parse_string_expr_value`, this has `\`` also.
fn parse_rune_literal(stripped string) rune {
	if stripped.len == 0 {
		return rune(0)
	}
	al := context.@allocator
	result := []u8{cap: int(stripped.len), @allocator: al}
	defer {
		result.free()
	}
	i := 0
	for i < int(stripped.len) {
		if stripped.at(i) == `\\` && i + 1 < int(stripped.len) {
			next :: stripped.at(i + 1)
			match next {
				`n` {
					result << `\n`
				}
				`t` {
					result << `\t`
				}
				`r` {
					result << `\r`
				}
				`\\` {
					result << `\\`
				}
				`0` {
					result << 0
				}
				`"` {
					result << `"`
				}
				`'` {
					result << `'`
				}
				`\`` {
					result << `\``
				}
				else {
					result << stripped.at(i)
					i += 1
					continue
				}
			}
			i += 2
		} else {
			result << stripped.at(i)
			i += 1
		}
	}
	decoded := result.bytestr(al)
	rs := decoded.runes(al)
	first :: if rs.len == 0 { rune(0) } else { rs[0] }
	al.free(decoded.str)
	rs.free()
	return first
}

pub fn (c &Compiler) expr(id ast.ExprId) {
	expr := c.ast.expr(id)
	match expr.kind {
		.context_expr {
			c.emit_op(.get_context)
		}
		.enum_value {
			// Should have been rewritten to MemberExpr by the CAT rewrite step
			panic('(${@code.file}:${@code.line}) EnumValueExpr ".${expr.data.ident.value}" should have been rewritten to MemberExpr by the CAT')
		}
		.comptime_const {
			// Should have been resolved to a literal by the CAT comptime step
			panic('(${@code.file}:${@code.line}) CompTimeConstExpr "@${expr.data.ct_const.namespace}.${expr.data.ct_const.value}" should have been resolved by the CAT')
		}
		.nil_lit {
			c.emit_op(.nil)
		}
		.prefix {
			c.prefix_expr(expr)
		}
		.group {
			c.expr(expr.data.group.left)
		}
		.infix {
			c.infix_expr(expr)
		}
		.basic_lit {
			c.basic_lit_expr(expr)
		}
		.ident {
			c.ident_expr(expr)
		}
		.assign {
			c.assign_expr(expr)
		}
		.struct_init {
			c.union_or_struct_init_expr(expr)
		}
		.member {
			c.member_expr(expr, id)
		}
		.array_init {
			if expr.data.array_ini.is_fixed {
				c.fixed_array_init_expr(expr, expr.data.array_ini.tid)
			} else {
				panic('(${@code.file}:${@code.line}) ArrayInitExpr should have been desugared by the CAT rewrite step')
			}
		}
		.map_init {
			panic('(${@code.file}:${@code.line}) MapInitExpr should have been desugared by `rewrite_map_exprs`')
		}
		.index {
			c.index_expr(expr)
		}
		.fn_expr {
			c.fn_expr(expr)
		}
		.call {
			c.call_expr(expr)
		}
		.comptime_expr {
			c.comp_time_expr(expr)
		}
		.if_expr {
			c.if_expr(expr)
		}
		.cast_expr {
			c.cast_expr(expr)
		}
		.error_expr {
			c.error(expr.data.err.text, pos: expr.pos)
		}
		.string_inter {
			panic('(${@code.file}:${@code.line}) Unexpected StringInterLitExpr reached. CAT should have desugared it')
		}
		.mark {
			panic('(${@code.file}:${@code.line}) Unexpected MarkExpr{.${expr.data.mark.mark_kind}} reached at ${expr.pos.line}:${expr.pos.col}')
		}
		.chan_expr {
			panic('(${@code.file}:${@code.line}) Unexpected ChanExpr reached at ${expr.pos.line}:${expr.pos.col}, it should have been desugared by the parser')
		}
	}
}

pub fn (c &Compiler) operator(tok token.Token) {
	match tok.kind {
		.plus {
			c.emit_op(.add)
		}
		.dash {
			c.emit_op(.subtract)
		}
		.star {
			c.emit_op(.multiply)
		}
		.slash {
			c.emit_op(.divide)
		}
		.eq {
			c.emit_op(.eq)
		}
		.ne {
			c.emit_op(.eq)
			c.emit_op(.not)
		}
		.lt {
			c.emit_op(.lt)
		}
		.le {
			c.emit_op(.le)
		}
		.gt {
			c.emit_op(.gt)
		}
		.ge {
			c.emit_op(.ge)
		}
		.not {
			c.emit_op(.not)
		}
		.amp {
			c.emit_op(.bit_and)
		}
		.pipe {
			c.emit_op(.bit_or)
		}
		.xor {
			c.emit_op(.bit_xor)
		}
		.mod {
			c.emit_op(.mod)
		}
		.left_shift {
			c.emit_op(.shl)
		}
		.right_shift {
			c.emit_op(.shr)
		}
		.unsigned_right_shift {
			c.emit_op(.ushr)
		}
		else {
			panic('Unexpected operator token kind: "${tok.kind}"')
		}
	}
}

// emit_injected_receiver_method emits the method `ident` of `expr`.
fn (c &Compiler) emit_injected_receiver_method(expr ast.Expr, ident string) {
	scope_id := expr.data.ident.scope_id
	left_expr := c.ast.expr(expr.data.ident.left)
	recv_type := c.infer.infer_type_of_expr(c.ast, scope_id, left_expr) or { return }
	resolved := c.facts().resolve_type(recv_type, scope_id, ptr: false)
	info :: c.facts().resolve_member(resolved, ident, scope_id) or {
		c.error('`${c.types_reg().ident(c.types_reg().with_refs(resolved, 0))}` has no field or method `${ident}`'@error,
			pos: expr.pos
		)
		return
	}
	if info.kind == .field {
		c.emit_member_field_access(expr, ident)
		return
	}
	c.emit_method_global(info.method_scope_id, expr.pos)
}

fn (c &Compiler) callee_fn_value_type(callee ast.Expr, scope_id string) ?types.TypeId {
	callee_type := c.infer.infer_type_of_expr(c.ast, scope_id, callee) or { return none }
	resolved := c.facts().resolve_type(callee_type, scope_id, alias: true)
	if c.types_reg().get(resolved).kind == .fn_type {
		return resolved
	}
	return none
}

// emit_call_result_member compiles `<call>.<ident>` where `fn_type` is the type of <call> (function or method).
fn (c &Compiler) emit_call_result_member(fn_type types.TypeId, fn_ident string, expr ast.Expr, ident string) {
	ts := c.types_reg()
	scope_id := expr.data.ident.scope_id
	ret_type := ts.get(fn_type).data.fnt.return_type
	if ret_type == types.c_tid_nothing {
		c.error('can not access `${ident}` since `${fn_ident}` does not return a value'@error,
			pos: expr.pos
		)
		return
	}

	// `(f() or { ... }).<ident>` (access value of option/result)
	resolved := c.facts().resolve_type(ts.unwrap_option_result(ret_type), scope_id)
	rrec :: ts.get(resolved)
	// TODO: use `match` instead of `if` here?
	if rrec.kind == .struct_type || rrec.kind == .union_type {
		has_field :: ts.has_field(resolved, ident)
		if has_field {
			c.emit_member_field_access(expr, ident)
		} else {
			struct_found :: c.facts().find_type_or_error(ts.ident(resolved), scope_id, module_scopes: true) or {
				c.error('(${@code.file}:${@code.line}) could not find type "${ts.ident(resolved)}": ${err.msg()}'@error,
					pos: expr.pos
				)
				return
			}
			c.emit_method_global(c.method_scope_id_of(struct_found.scope_name, ts.ident(resolved), ident), expr.pos)
		}
		return
	}
	if rrec.kind == .string_type {
		c.emit_builtin_complex_member(w.c_builtin_string_ident, scope_id, expr, ident)
		return
	}
	if rrec.kind == .rune_type {
		rune_found :: c.facts().find_type_or_error(w.c_builtin_rune_ident, w.c_global_ident) or {
			c.error('(${@code.file}:${@code.line}) could not find builtin "${w.c_builtin_rune_ident}" type: ${err.msg()}'@error,
				pos: expr.pos
			)
			return
		}
		c.emit_method_global(c.method_scope_id_of(rune_found.scope_name, w.c_builtin_rune_ident, ident), expr.pos)
		return
	}
	if rrec.kind == .array {
		if !c.try_emit_user_array_method(scope_id, ts.ident(resolved), ident, expr.pos) {
			c.emit_builtin_complex_member(w.c_builtin_array_ident, scope_id, expr, ident)
		}
		return
	}
	if rrec.kind == .map_type {
		if !c.try_emit_user_map_method(scope_id, ts.ident(resolved), ident, expr.pos) {
			c.emit_builtin_complex_member(w.c_builtin_map_ident, scope_id, expr, ident)
		}
		return
	}
	panic('(${@code.file}:${@code.line}) unhandled member access "${ident}" on call to "${fn_ident}" returning "${rrec.kind}"')
}

// emit_builtin_complex_member compiles `<expr>.member` where <expr> is a builtin type struct (`array`, `map`, `string`).
fn (c &Compiler) emit_builtin_complex_member(builtin_ident string, scope_id string, expr ast.Expr, ident string) {
	builtin_found :: c.facts().find_type_or_error(builtin_ident, scope_id) or {
		c.error('(${@code.file}:${@code.line}) could not find builtin "${builtin_ident}" type: ${err.msg()}'@error,
			pos: expr.pos
		)
		return
	}
	if c.types_reg().get(builtin_found.tid).kind == .struct_type && c.types_reg().has_field(builtin_found.tid, ident) {
		c.emit_member_field_access(expr, ident)
	} else {
		c.emit_method_global(c.method_scope_id_of(builtin_found.scope_name, builtin_ident, ident), expr.pos)
	}
}

// emit_alias_member compiles `<alias>.member`.
fn (c &Compiler) emit_alias_member(alias_t types.TypeId, expr ast.Expr, ident string) {
	ts := c.types_reg()
	scope_id := expr.data.ident.scope_id
	unwrapped := c.facts().resolve_type(alias_t, scope_id, ptr: false, alias: true)
	if ts.kind_of(unwrapped) == .fixed_array && !ts.is_ref(unwrapped) {
		c.emit_fixed_array_member(unwrapped, false, expr, ident)
		return
	}
	if ts.kind_of(unwrapped) == .enum_type && !ts.is_ref(unwrapped) {
		if ts.has_field(unwrapped, ident) {
			c.emit_enum_value(unwrapped, ts.enum_field_value(unwrapped, ident))
			return
		}
	}
	info :: c.facts().resolve_member(alias_t, ident, scope_id) or {
		c.error('(${@code.file}:${@code.line}) alias `${ts.get(alias_t).data.al.ident}` has no field or method `${ident}`'@error,
			pos: expr.pos
		)
		return
	}
	if info.kind == .field {
		c.emit_member_field_access(expr, ident)
		return
	}
	c.emit_method_global(info.method_scope_id, expr.pos)
}

fn (c &Compiler) compile_module_fn_ref(ident string) bool {
	mfacts :: c.facts()
	for _, m in mfacts.modules {
		module_ast := m.code_ast
		for stmt_id in module_ast.body {
			stmt := module_ast.stmt(stmt_id)
			if stmt.kind == .decl && stmt.data.decl.ident == ident {
				value_expr := module_ast.expr(stmt.data.decl.value)
				if value_expr.kind == .fn_expr && !module_ast.fn_data(value_expr).is_method
					&& module_ast.fn_data(value_expr).foreign_lib == '' {
					c.compile_top_level_fn(module_ast, stmt.data.decl.value)
					return true
				}
			}
		}
	}
	return false
}

// emit_fixed_array_member emits `.len` or resolves a method call for a `[<length expr>]<Type>` (or `&[<length expr>]<Type>`) receiver.
fn (c &Compiler) emit_fixed_array_member(fa types.TypeId, via_pointer bool, expr ast.Expr, ident string) {
	ts := c.types_reg()
	if ident == w.c_array_len_field {
		// fixed array length is part the type
		c.emit_constant(int(ts.get(fa).data.fa.len))
		return
	}
	if !c.try_emit_user_array_method(expr.data.ident.scope_id, ts.ident(fa), ident, expr.pos) {
		recv_disp :: if via_pointer { '`&${ts.ident(fa)}`' } else { '`${ts.ident(fa)}`' }
		c.error('(${@code.file}:${@code.line}) no method "${ident}" on ${recv_disp}'@error,
			pos: expr.pos
		)
		context.@allocator.free(recv_disp.str)
	}
}

// emit_array_member resolves a field or method access for a `[]<Type>` (or `&[]<Type>`) receiver.
// NOTE: User methods on `[]Type` (registered at `<scope>.[]Type.<m>`) have precedence over builtin `array` fields/methods
fn (c &Compiler) emit_array_member(arr types.TypeId, expr ast.Expr, ident string) {
	ts := c.types_reg()
	scope_id := expr.data.ident.scope_id
	if c.try_emit_user_array_method(scope_id, ts.ident(arr), ident, expr.pos) {
		return
	}
	array_found :: c.facts().find_type_or_error(w.c_builtin_array_ident, w.c_global_ident) or {
		panic('(${@code.file}:${@code.line}) could not find builtin "array" type: ${err.msg()}')
	}
	if ts.kind_of(array_found.tid) == .struct_type {
		if ts.has_field(array_found.tid, ident) {
			c.emit_member_field_access(expr, ident)
		} else {
			c.emit_method_global(c.method_scope_id_of(array_found.scope_name, w.c_builtin_array_ident, ident), expr.pos)
		}
	} else {
		panic('(${@code.file}:${@code.line}) builtin "array" should be a struct type')
	}
}

// fixed_array_init_expr emits a `[<length expr>]<Type>{...}` literal
pub fn (c &Compiler) fixed_array_init_expr(expr ast.Expr, fa types.TypeId) {
	ts := c.types_reg()
	fa_len := ts.get(fa).data.fa.len
	if fa_len < 0 {
		c.error('(${@code.file}:${@code.line}) fixed-size array size "${ts.ident(fa)}" could not be resolved at compile time'@error,
			pos: expr.pos
		)
		return
	}
	assert fa_len <= int(max_u16), 'fixed-size array exceeds 65535 elements'
	type_id := c.rt_type_id(fa, c.ast.scope_id)
	if type_id == u16(bytecode.c_rt_none) {
		c.error('(${@code.file}:${@code.line}) could not describe "${ts.ident(fa)}" at runtime'@error, pos: expr.pos)
		return
	}
	elem_tid := c.rt_types().get(type_id).elem
	c.emit_aggregate_storage(type_id)
	if expr.data.array_ini.init_id != ast.c_nothing {
		fill_slot := c.add_frame_slot(elem_tid, u16(bytecode.c_rt_none))
		c.emit_op_u32(.frame_addr, fill_slot)
		c.expr(expr.data.array_ini.init_id)
		c.emit_op_short(.store, elem_tid)
		for i in 0..fa_len {
			c.emit_op(.dup)
			c.emit_constant(int(i))
			c.emit_op_short(.elem, elem_tid)
			c.emit_op_u32(.frame_addr, fill_slot)
			c.emit_op_short(.load, elem_tid)
			c.emit_op_short(.store, elem_tid)
		}
		c.emit_op_short(.load, type_id)
		return
	}
	// NOTE: Cat pad (please keep comments in sync: `pad_fixed_array_init`): `pad_fixed_array_init` pads this.
	assert expr.data.array_ini.exprs.len == fa_len, '(${@code.file}:${@code.line}) fixed-size array initializer has ${expr.data.array_ini.exprs.len} values but type `${ts.ident(fa)}` expects ${fa_len}; CAT should have padded.'
	for i, elem_id in expr.data.array_ini.exprs {
		c.emit_op(.dup)
		c.emit_constant(int(i))
		c.emit_op_short(.elem, elem_tid)
		c.expr(elem_id)
		c.emit_op_short(.store, elem_tid)
	}
	c.emit_op_short(.load, type_id)
}

// index_expr emits `<left>[<index>]`
fn (c &Compiler) index_expr(expr ast.Expr) {
	ts := c.types_reg()
	base_tid := c.base_type_id(expr.data.index.left, c.ast.scope_id)
	if c.rt_types().get(base_tid).kind == .string {
		// `s[i]` is the `i`th byte of the bytes the string points at
		u8_tid := c.rt_type_id(ts.add_primitive(.u8), c.ast.scope_id)
		c.expr(expr.data.index.left)
		str_tid := c.emit_field_addr(base_tid, w.c_string_str_field, expr.pos)
		c.emit_op_short(.load, str_tid)
		c.expr(expr.data.index.right)
		c.emit_op_short(.elem, u8_tid)
		c.emit_op_short(.load, u8_tid)
		return
	}
	index_elem :: c.index_elem_type(base_tid) or {
		c.error('(${@code.file}:${@code.line}) can not index a "${c.rt_types().get(base_tid).ident}" value'@error,
			pos: expr.pos
		)
		return
	}
	elem_tid :: index_elem.elem
	through_array :: index_elem.through_array
	// untyped `&void` indexes bytes, like C's `((char *)p)[i]`
	elem := if elem_tid == u16(bytecode.c_rt_none) {
		c.rt_type_id(ts.add_primitive(.u8), c.ast.scope_id)
	} else {
		elem_tid
	}
	c.expr(expr.data.index.left)
	base_rt := c.rt_types().get(base_tid)
	if through_array && base_rt.kind == .ptr {
		// `&[]T` through the pointer
		c.emit_op_short(.load, base_rt.elem)
	}
	checked := c.bounds_checking() && !expr.data.index.is_checked
	if through_array && !checked {
		array_tid := if base_rt.kind == .ptr { base_rt.elem } else { base_tid }
		data_tid := c.emit_field_addr(array_tid, w.c_array_data_field, expr.pos)
		c.emit_op_short(.load, data_tid)
	}
	c.expr(expr.data.index.right)
	if through_array && checked {
		c.emit_op_short(.array_index, elem)
	} else {
		c.emit_op_short(.elem, elem)
	}
	c.emit_op_short(.load, elem)
}

// bounds_checking returns `true` unless the build has `-no-bounds-checking`.
@[inline]
fn (c &Compiler) bounds_checking() bool {
	return !c.facts().env.has_define(w.c_no_bounds_checking_define)
}

fn (c &Compiler) compile_top_level_fn(code_ast &ast.Ast, value ast.ExprId) {
	saved_ast :: c.ast
	c.ast = code_ast
	c.is_top_level_fn = true
	c.expr(value)
	c.is_top_level_fn = false
	c.ast = saved_ast
}

fn (c &Compiler) root() &Compiler {
	r := c
	for r.enclosing != nil {
		r = r.enclosing
	}
	return r
}

pub fn (c &Compiler) fn_expr(expr ast.Expr) {
	top_level :: c.is_top_level_fn
	c.is_top_level_fn = false
	fe :: c.ast.fn_data(expr)
	ts := c.types_reg()
	if fe.foreign_lib != '' {
		foreign_lib := fe.foreign_lib
		if c.facts().find_var(foreign_lib, fe.scope_id) <= 0 {
			c.error('(${@code.file}:${@code.line}) type of "${foreign_lib}" (should be `\$foreign ${foreign_lib}`) should have a known var type at this point: not found'@error,
				pos: expr.pos
			)
			return
		}
		if c.find_type(fe.value, fe.scope_id) <= 0 {
			c.error('(${@code.file}:${@code.line}) type of "${fe.value}" (marked as `\$foreign`) should have a known type at this point: not found'@error,
				pos: expr.pos
			)
			return
		}
		// TODO: find out if some kind of pre-loading of the lib is worth it (vm -> .ffi_load { ffi.ensure_access(...) } ) ?
		return
	}

	nc := make(Config{
		...c.config
		wtrace: c.config.wtrace.bump_level()
	})

	// mut nc := new_compiler(c.config)
	nc.enclosing = if top_level { c.root() } else { c }
	nc.ast = c.ast
	nc.init(.function)
	nc.cur_return_type = fe.return_tid
	nc.captures = fe.captures
	nc.addr_taken.free()
	nc.addr_taken = c.addr_taken.clone(c.config.allocator)
	if c.facts().code.has_context {
		// Every frame reserves space for its own `context` copy, so a callee writing to it never leaks back to its caller.
		nc.context_slot = nc.add_frame_slot(nc.context_type_id(), u16(bytecode.c_rt_none))
	}

	fn_scope_id := ast.fn_scope_id(ts, c.ast.fn_data(expr))
	self_ident := if fe.is_method { fn_scope_id } else { fe.value }
	nc.define_var(self_ident, scope: .function, has_scope: true, is_const: true)
	for param in fe.params {
		// eprintln('compiler (${ptr_str(c)}) transferring ${expr.captures.len} params')
		declared := nc.define_var(param.ident, is_const: true)
		param_type := nc.variadic_param_type(types.ParamRec{
			ident:       param.ident
			tid:         param.tid
			is_variadic: param.is_variadic
		})
		param_tid := nc.rt_type_id(param_type, fn_scope_id)
		param_symbol :: nc.give_storage(declared, param_tid)
		if param_symbol.in_data {
			nc.param_copies << bytecode.ParamCopy{
				slot:      u16(param_symbol.index)
				data_slot: param_symbol.data_slot
				type_id:   param_tid
			}
		} else if !param.is_variadic && param_tid != u16(bytecode.c_rt_none) {
			kind :: nc.rt_types().get(param_tid).kind
			if kind == .array || kind == .map {
				nc.ref_params[u16(param_symbol.index)] = param_tid
			}
		}
	}
	arity :: fe.params.len
	// eprintln('compiler (${ptr_str(nc)}) is compiling...')
	nc.compile_stmt(fe.body) or {
		panic('TODO: this needs fixing. Nested compiler errored with: ${err.msg()}')
	}

	capture_errors := []string{@allocator: c.config.allocator}
	defer {
		capture_errors.free()
	}

	// eprintln('compiler (${ptr_str(c)}) transferring ${expr.captures.len} captures')
	for capture in fe.captures {
		v :: c.resolve_var(capture.ident) or {
			c.error('(${@code.file}:${@code.line}) resolving of "${capture.ident}" failed: ${err.msg()}'@error,
				pos: expr.pos
			)
			nc.fun.chunk.free()
			nc.shutdown()
			return
		}

		// eprintln('compiler (${ptr_str(c)}) transferred capture "${capture.ident}" as "${v.scope}"')
		if v.scope == .global {
			capture_errors << '(${@code.file}:${@code.line}) no need to capture variable "${capture.ident}" from global scope'@error
		}
	}

	// TODO: should be a CAT check error...
	if capture_errors.len > 0 {
		for capture_error in capture_errors {
			c.error(capture_error, pos: expr.pos)
		}
		nc.fun.chunk.free()
		nc.shutdown()
		return
	}

	for symbol in nc.free_symbols {
		// eprintln('compiler (${ptr_str(c)}) loading free (captured) symbol "${symbol.ident}"')
		if ast.captured_by_ref(fe.captures, symbol.ident) {
			c.emit_addr_of_symbol(symbol, expr.pos)
		} else {
			c.load_symbol(symbol)
		}
	}

	// transfer errors
	if nc.errors.len > 0 {
		for e in nc.errors {
			c.errors << e
		}
	}

	return_tid := if fe.return_tid != types.c_tid_nothing {
		nc.rt_type_id(fe.return_tid, fn_scope_id)
	} else {
		u16(bytecode.c_rt_none)
	}
	fun := nc.make_fn(fe.value, arity)
	fun.has_sret = return_tid != u16(bytecode.c_rt_none) && nc.is_aggregate_type(return_tid)
	nc.shutdown()
	// NOTE: no need to restore "current": current = current->enclosing;
	// NOTE: not on heap currently
	// unsafe { free(nc) }

	c.emit_closure(fun, fe.captures.len)
}

pub fn (c &Compiler) call_expr(expr ast.Expr) {
	call :: expr.data.call
	arg_count := call.exprs.len
	ts := c.types_reg()

	if arg_count > 255 {
		fn_name :: c.facts().call_expr_fn_name(c.ast, expr)
		c.error('(${@code.file}:${@code.line}) function "${fn_name}" argument list is > 255 (too many)'@error,
			pos: expr.pos
		)
		return
	}

	if call.is_spawn {
		c.spawn_expr(expr, arg_count)
		return
	}

	callee := c.ast.expr(call.left)
	if ast.is_closure_free_call(callee) {
		c.expr(call.exprs[0])
		c.emit_op(.closure_free)
		c.emit_op(.nil) // value of call
		return
	}
	if callee.kind != .fn_expr {
		if fn_type := c.callee_fn_value_type(callee, call.scope_id) {
			if ts.get(fn_type).data.fnt.is_c_abi {
				// a C fn pointer value
				c.expr(call.left)
				for arg_expr in call.exprs {
					c.expr(arg_expr)
				}
				c.emit_call_c_ptr(c.facts().resolve_type(fn_type, call.scope_id, ptr: false, alias: true, nested: true), arg_count)
				return
			}
		}
	}
	if callee.kind == .member {
		callee_left :: c.ast.expr(callee.data.ident.left)
		if callee_left.kind == .ident {
			ident_left := callee_left.data.ident.value
			if module_ast := c.facts().module_ast_of(ident_left, callee.data.ident.scope_id) {
				for stmt_id in module_ast.body {
					stmt :: module_ast.stmt(stmt_id)
					if stmt.kind == .decl {
						if stmt.data.decl.ident == callee.data.ident.value {
							stmt_value := module_ast.expr(stmt.data.decl.value)
							if stmt_value.kind == .fn_expr {
								if module_ast.fn_data(stmt_value).is_method {
									continue
								}
								// mod.func(...)
								if module_ast.fn_data(stmt_value).foreign_lib != '' {
									module_scope_id := module_ast.scope_id
									ident_type := c.find_type(module_ast.fn_data(stmt_value).value, module_scope_id)
									if ident_type <= 0 {
										saved_ast :: c.ast
										c.ast = module_ast
										c.expr(stmt.data.decl.value)
										c.ast = saved_ast
										break
									}
									if ts.kind_of(ident_type) == .fn_type {
										if ts.get(ident_type).data.fnt.foreign.type != 0 {
											resolved_fn := c.facts().resolve_type(ident_type, call.scope_id, ptr: false, alias: true, nested: true)
											ffi_fn := bytecode.ffi_symbol_make_fn(ts, module_ast.fn_data(stmt_value).value, resolved_fn)
											for arg_expr in call.exprs {
												c.expr(arg_expr)
											}
											c.emit_call_ffi(ffi_fn, arg_count)
											return
										}
									}
								}
							}
							c.compile_top_level_fn(module_ast, stmt.data.decl.value)
							c.emit_args(expr)
							c.emit_call(expr, arg_count)
							c.emit_call_option_result_handling(expr)
							return
						}
					}
				}
			}
		}
	}

	if callee.kind == .ident {
		c.call_ident_expr(expr, callee)
		return
	}

	c.compile_callee(expr)
	c.emit_args(expr)
	c.emit_call(expr, arg_count)
	c.emit_call_option_result_handling(expr)
}

fn (c &Compiler) compile_callee(expr ast.Expr) {
	prev_receiver :: c.cur_callee_receiver
	callee := c.ast.expr(expr.data.call.left)
	if callee.kind == .member && expr.data.call.exprs.len > 0 && callee.data.ident.left == expr.data.call.exprs[0] {
		c.cur_callee_receiver = callee.data.ident.left
	} else {
		c.cur_callee_receiver = ast.c_nothing
	}
	c.expr(expr.data.call.left)
	c.cur_callee_receiver = prev_receiver
}

// spawn_expr compiles `spawn <call expr>`.
fn (c &Compiler) spawn_expr(expr ast.Expr, arg_count int) {
	// NOTE: W's VM support the `spwan`/`thread` syntax but executes synchronously
	thread_type := expr.data.call.thread_tid
	if thread_type == 0 {
		c.error('(${@code.file}:${@code.line}) `spawn` has no resolved `thread` type. This is a compiler bug'@error,
			pos: expr.pos
		)
		return
	}

	c.compile_callee(expr)
	for arg_expr in expr.data.call.exprs {
		c.expr(arg_expr)
	}
	c.emit_spawn(c.types_reg().with_refs(thread_type, 0), expr.data.call.scope_id, arg_count)
}

// emit_set_var emits `.set_global` or `.set_local` (based on `symbol`'s scope) as a way to store the value on the top of the stack.
fn (c &Compiler) emit_set_var(symbol Symbol) {
	if symbol.scope == .global {
		c.emit_op_short(.set_global, u16(symbol.index))
	} else if symbol.scope == .local {
		c.emit_op_short(.set_local, u16(symbol.index))
	} else {
		panic('(${@code.file}:${@code.line}) unsupported scope ${symbol.scope} for variable assignment')
	}
}

// emit_call_option_result_handling emit byte code for option/result call's `or { }` or `!`/`?` propagation.
fn (c &Compiler) emit_call_option_result_handling(expr ast.Expr) {
	if expr.data.call.propagate != .none {
		no_opt_res := c.emit_jump(.jump_if_no_opt_res) // ok: skip the bubble, value stays on the stack
		c.emit_op(.return_propagate) // error/none: bubble the error up to the enclosing function
		c.patch_jump(no_opt_res, c.code_end())
		return
	}
	if expr.data.call.or_block == ast.c_nothing {
		return
	}
	no_opt_res := c.emit_jump(.jump_if_no_opt_res)
	c.emit_op(.clear_opt_res) // option/result "is handled here" so we clear the active flag
	// emit / create a local `IError`, or nil for `none`
	prev_num_defs := c.num_defs

	// TODO: can this be fixed in the CAT?
	// NOTE: shadow the `err` in nested `x() or { y() or {} return err }`
	shadowed_err := c.shadow_var(w.c_or_err_ident)
	if ierror_type := c.type_id_of_ident(w.c_builtin_ierror_ident, w.c_global_ident) {
		// the slot contains the address of the `IError` in the call's frame storage
		err_symbol := shadowed_err.symbol
		err_symbol.type_id = ierror_type
		c.symbols[w.c_or_err_ident] = err_symbol
	}
	c.emit_set_var(shadowed_err.symbol)
	c.or_block_value(expr.data.call.or_block) // run the handler, leaving its result value on the stack
	c.unshadow_var(w.c_or_err_ident, shadowed_err)
	c.restore_num_defs(prev_num_defs)
	c.patch_jump(no_opt_res, c.code_end())
}

fn (c &Compiler) or_block_value(block_id ast.StmtId) {
	block := c.ast.stmt(block_id)
	if block.kind != .block {
		c.emit_op(.nil)
		return
	}
	c.block_stmt(block)
	if c.is_last_op(.pop) {
		// block ended in expression statement
		c.remove_last_op()
	} else {
		// block ended with void or similar
		c.emit_op(.nil)
	}
}

// if_unwrap_expr compiles option/result unwrap `if x := f() { body } [else { ... }]`, `as_value`
// leaves each branch's value on the stack.
fn (c &Compiler) if_unwrap_expr(expr ast.Expr, as_value bool) {
	ie :: expr.data.if
	c.expr(ie.cond)
	prev_num_defs := c.num_defs
	shadowed_x := c.shadow_var(ie.unwrap_ident)
	x_sym := c.give_storage(shadowed_x.symbol, c.base_type_id(ie.cond, c.ast.scope_id))
	c.emit_set_var(x_sym)
	c.emit_move_slot_to_storage(x_sym, expr.pos)
	to_body := c.emit_jump(.jump_if_no_opt_res)
	// none/error path
	c.emit_op(.clear_opt_res)
	if ie.else_id != ast.c_nothing {
		c.if_branch(ie.else_id, as_value)
	}
	to_end := c.emit_jump(.jump)
	c.patch_jump(to_body, c.code_end())
	c.if_branch(ie.body, as_value)
	c.patch_jump(to_end, c.code_end())
	c.unshadow_var(ie.unwrap_ident, shadowed_x)
	c.restore_num_defs(prev_num_defs)
}

pub fn (c &Compiler) comp_time_expr(expr ast.Expr) {
	// `$sizeof` and `$offsetof` depend on the host the program runs on
	match expr.data.ct.ct_ident {
		.sizeof {
			c.emit_op_short(.size_of, c.rt_type_id(expr.data.ct.poly_args[0], c.ast.scope_id))
			return
		}
		.offsetof {
			type_id :: c.rt_type_id(expr.data.ct.poly_args[0], c.ast.scope_id)
			field_index :: c.ast.expr(expr.data.ct.left).data.lit.value.int()
			if field_index >= 0 && field_index < c.rt_types().get(type_id).fields.len {
				c.emit_op_short(.offset_of, type_id)
				c.emit_short(u16(field_index))
				return
			}
		}
		else {}
	}

	// NOTE: Compile time expressions should have been resolved to AST literals etc. at this point
	c.error('(${@code.file}:${@code.line}) unexpected compile time expression "${expr.data.ct.ct_ident}"'@error,
		pos: expr.pos
	)
}

// if_branch compiles an `if` branch body.
// For `if` *statement* branch value is popped from the stack.
// For `if` *expression* (`var := if <expr> { x } else { y }`) branch value is left on the stack.
fn (c &Compiler) if_branch(body_id ast.StmtId, as_value bool) {
	if !as_value {
		c.stmt(body_id)
		return
	}
	if nested := c.if_branch_trailing_if(body_id) {
		// branch ends in nested `if` that'll produce the branch value
		block :: c.ast.stmt(body_id)
		prev_num_defs := c.num_defs
		for i in 0..block.data.block.body.len - 1 {
			c.stmt(block.data.block.body[i])
		}
		c.if_expr_as(nested, true)
		if block.data.block.is_scoped {
			c.delete_anon_local_symbols(prev_num_defs)
			c.restore_num_defs(prev_num_defs)
		}
		return
	}
	c.stmt(body_id)
	if c.is_last_op(.pop) {
		c.remove_last_op()
	}
}

// if_branch_trailing_if returns the "end" `if` expression of a branch.
fn (c &Compiler) if_branch_trailing_if(body_id ast.StmtId) ?ast.Expr {
	body :: c.ast.stmt(body_id)
	if body.kind == .block {
		if body.data.block.body.len == 0 {
			return none
		}
		last :: c.ast.stmt(body.data.block.body[body.data.block.body.len - 1])
		if last.kind == .expr_stmt {
			nested :: c.ast.expr(last.data.es.expr)
			if nested.kind == .if_expr {
				if nested.data.if.is_expr || nested.data.if.unwrap_ident != '' {
					return none
				}
				return nested
			}
		}
	}
	return none
}

pub fn (c &Compiler) if_expr(expr ast.Expr) {
	c.if_expr_as(expr, expr.data.if.is_expr)
}

// if_expr_as compiles an `if` expression, `as_value` leaves each branch's value on the stack.
fn (c &Compiler) if_expr_as(expr ast.Expr, as_value bool) {
	ie :: expr.data.if
	if ie.unwrap_ident != '' {
		c.if_unwrap_expr(expr, as_value)
		return
	}
	exits_from := c.exits.len

	c.expr(ie.cond)

	if_false_jump_pos := c.emit_jump(.jump_if_false) // when `if` expr is `false` jump to this position
	c.emit_op(.pop) // eat condition left on the stack

	c.if_branch(ie.body, as_value) // "Consequence" -> if { <consequence> }

	has_elseif :: ie.elseif.len > 0

	c.exits << c.emit_jump(.jump) // when `if` is done executing jump to this position
	elseif_false_jump_pos := -1
	if has_elseif {
		c.patch_jump(if_false_jump_pos, c.code_end()) // if top `if` expr is `false` it should go here
		c.emit_op(.pop) // eat if condition left on the stack
		for expr_elif in ie.elseif {
			if elseif_false_jump_pos > -1 {
				c.patch_jump(elseif_false_jump_pos, c.code_end()) // if prev `elseif` expr is `false` it should go here
				c.emit_op(.pop) // eat elseif condition left on the stack
			}
			for prelude_stmt in expr_elif.prelude {
				c.stmt(prelude_stmt)
			}
			c.expr(expr_elif.cond)

			elseif_false_jump_pos = c.emit_jump(.jump_if_false) // if this `elseif` is false it should go here
			c.emit_op(.pop) // eat elseif condition left on the stack

			c.if_branch(expr_elif.body, as_value) // "Consequence" -> else if { <consequence> }

			c.exits << c.emit_jump(.jump)
		}
	}

	if ie.else_id != ast.c_nothing {
		if has_elseif {
			if elseif_false_jump_pos > -1 {
				c.patch_jump(elseif_false_jump_pos, c.code_end()) // if last `else if` expr is `false` it should go here
				c.emit_op(.pop) // eat elseif condition left on the stack
			}
		} else {
			c.patch_jump(if_false_jump_pos, c.code_end()) // if top `if` expr is `false` it should go here
			c.emit_op(.pop) // eat if condition left on the stack
		}
		c.if_branch(ie.else_id, as_value) // "Alternative" -> else { <alternative> }
	} else {
		if elseif_false_jump_pos > -1 {
			c.patch_jump(elseif_false_jump_pos, c.code_end())
		} else if !has_elseif {
			c.patch_jump(if_false_jump_pos, c.code_end())
		}
		c.emit_op(.pop) // eat condition left on the stack
	}

	after_else_pos := c.code_end()
	c.patch_jumps_to(&c.exits, exits_from, after_else_pos)
}

fn (c &Compiler) const_enum_cast_value(expr ast.Expr) ?ConstEnumCastValueRetRes {
	ts := c.types_reg()
	target := ts.unwrap_alias(expr.data.group.tid)
	if ts.is_ref(target) {
		return none
	}
	inner := c.ast.expr(expr.data.group.left)
	if inner.kind != .basic_lit {
		return none
	}
	if inner.data.lit.lit_kind != .integer {
		return none
	}
	resolved := target
	if ts.kind_of(target) == .tref {
		resolved = c.facts().resolve_type(target, ts.get(target).data.type_name.scope_id, ptr: false, alias: true)
	}
	if ts.kind_of(resolved) != .enum_type {
		return none
	}
	value :: inner.data.lit.value.i64()
	for field in ts.get(resolved).data.en.enum_fields {
		if field.value == value {
			return ConstEnumCastValueRetRes{
				enum_type: resolved
				value:     field.value
			}
		}
	}
	return none
}

fn (c &Compiler) prefix_expr(expr ast.Expr) {
	operator :: expr.data.prefix.operator
	if operator.kind == .amp {
		// Count the chain of & prefixes and extract the innermost expression.
		// &ident (depth 1): addr_of
		// &&ident (depth 2): load + deref
		// &&&&ident (depth 4): load + 2 derefs
		// Odd depth >= 3: error (addr_of on a stack value is not supported)
		depth := 1
		cur_id := expr.data.prefix.right
		cur := c.ast.expr(cur_id)
		for {
			if cur.kind == .prefix {
				if cur.data.prefix.operator.kind == .amp {
					depth += 1
					cur_id = cur.data.prefix.right
					cur = c.ast.expr(cur_id)
					continue
				}
			}
			break
		}
		if cur.kind == .ident {
			ident := cur.data.ident.value
			if depth == 1 {
				// &ident = address of the variable placement/storage in memory
				symbol := c.resolve_var(ident) or {
					c.error('resolving "${ident}" for address-of failed: ${err.msg()}'@error,
						pos: operator.pos
					)
					return
				}
				c.emit_addr_of_symbol(symbol, operator.pos)
			} else if depth % 2 == 0 {
				// &&ident, &&&&ident, ... - load + N-1 loads through the pointer
				symbol := c.resolve_var(ident) or {
					c.error('resolving "${ident}" for dereference failed: ${err.msg()}'@error,
						pos: operator.pos
					)
					return
				}
				c.load_symbol(symbol)
				for _ in 0..depth / 2 {
					c.emit_load_pointee(cur_id, cur.data.ident.scope_id)
				}
			} else {
				// &&&ident, &&&&&ident, ... - cannot take address of a dereferenced value
				c.error('cannot take address of a dereferenced value (odd & depth ${depth})'@error,
					pos: operator.pos
				)
			}
		} else if depth == 1 && (cur.kind == .member || cur.kind == .index) {
			// `&s.field` / `&a[i]`
			c.expr(expr.data.prefix.right)
			op_code := bytecode.OpCode(c.fun.chunk.code[c.i_last_op])
			if op_code == .reinterpret {
				c.remove_last_op()
				c.i_last_op = c.i_prev_op
				op_code = bytecode.OpCode(c.fun.chunk.code[c.i_last_op])
			}
			if op_code == .load {
				c.remove_last_op()
			} else {
				c.error('(${@code.file}:${@code.line}) cannot take the address of this expression (no load to drop, got ${op_code})'@error,
					pos: operator.pos
				)
			}
		} else {
			c.error('"&" only supported on identifiers, fields and elements',
				pos:     operator.pos
				details: w.Details{
					text: 'Use `instance := &Type{}; func(instance)` instead of `func(&Type{})`'
				}
			)
		}
	} else {
		c.expr(expr.data.prefix.right)
		if operator.kind == .dash {
			c.emit_op(.negate)
		} else if operator.kind == .not {
			c.emit_op(.not)
		} else if operator.kind == .bit_not {
			c.emit_op(.bit_not)
		} else if operator.kind == .star {
			c.emit_load_pointee(expr.data.prefix.right, c.ast.scope_id)
		} else {
			c.error('only "-", "!", "~", "&" and "*" allowed in front of expressions',
				pos: operator.pos
			)
		}
	}
}

fn (c &Compiler) infix_expr(expr ast.Expr) {
	chain := []ast.Expr{@allocator: c.config.allocator}
	defer {
		chain.free()
	}
	node := expr
	leaf_id := expr.data.infix.left
	for {
		chain << node
		left :: c.ast.expr(node.data.infix.left)
		if left.kind == .infix {
			node = left
		} else {
			leaf_id = node.data.infix.left
			break
		}
	}
	c.expr(leaf_id)
	for i := chain.len - 1; i >= 0; i-- {
		n :: chain[i]
		if n.data.infix.operator.kind == .and || n.data.infix.operator.kind == .or {
			// Logical expressions &&, ||
			after_left_jump_pos := if n.data.infix.operator.kind == .and {
				c.emit_jump(.jump_if_false)
			} else {
				c.emit_jump(.jump_if_true)
			}
			c.emit_op(.pop)
			c.expr(n.data.infix.right)
			c.patch_jump(after_left_jump_pos, c.code_end())
		} else {
			c.expr(n.data.infix.right)
			c.operator(n.data.infix.operator)
		}
	}
}

fn (c &Compiler) basic_lit_expr(expr ast.Expr) {
	match expr.data.lit.lit_kind {
		.integer {
			c.emit_constant(parse_integer_literal(c.memory(), expr.data.lit.value, expr.data.lit.lit_type))
		}
		.float {
			raw := expr.data.lit.value.replace('_', '', context.@allocator) // like cgen's gen_basic_lit
			if expr.data.lit.lit_type == .f32 {
				c.emit_constant(f32(raw.f64()))
			} else {
				// `.unknown` ... default to `f64`
				c.emit_constant(raw.f64())
			}
			context.@allocator.free(raw.str)
		}
		.string {
			c.emit_constant(c.memory().string_value(expr.data.lit.value))
		}
		.cstring {
			ptr := c.memory().alloc_cstring(expr.data.lit.value)
			c.emit_constant(ptr)
		}
		.bool {
			if expr.data.lit.value == 'true' {
				c.emit_op(.true)
			} else {
				c.emit_op(.false)
			}
		}
		.rune {
			c.emit_constant(rune_literal_value(c.memory(), parse_rune_literal(expr.data.lit.value), expr.data.lit.lit_type))
		}
	}
}

// rune_literal_value returns `r` as a value of integer type `target`.
fn rune_literal_value(m &vm.Memory, r rune, target types.Prim) bytecode.Value {
	code :: u32(r)
	match target {
		.i8 { return m.make_value(i8(code)) }
		.i16 { return m.make_value(i16(code)) }
		.i32 { return m.make_value(i32(code)) }
		.int { return m.make_value(int(code)) }
		.i64 { return m.make_value(i64(code)) }
		.isize { return m.make_value(isize(code)) }
		.u8 { return m.make_value(u8(code)) }
		.u16 { return m.make_value(u16(code)) }
		.u32 { return m.make_value(code) }
		.u64 { return m.make_value(u64(code)) }
		.usize { return m.make_value(usize(code)) }
		else { return m.make_value(r) }
	}
}

fn (c &Compiler) ident_expr(expr ast.Expr) {
	var_ident := expr.data.ident.value
	mfacts := c.facts()
	r := mfacts.find_object(var_ident, expr.data.ident.scope_id)
	if r.found() {
		var := mfacts.object_at(r.si, r.oi)
		if var.kind == .var_obj && var.foreign.type != 0 {
			c.emit_ffi_var(.read_ffi_var, bytecode.ffi_symbol_make_var(c.types_reg(), var_ident, var.tid, var.foreign))
			return
		}
	}
	symbol := c.resolve_module_var(var_ident) or {
		for stmt_id in c.ast.body {
			stmt :: c.ast.stmt(stmt_id)
			if stmt.kind == .decl {
				if stmt.data.decl.ident == var_ident {
					value_expr := c.ast.expr(stmt.data.decl.value)
					if value_expr.kind == .fn_expr {
						if c.ast.fn_data(value_expr).is_method {
							continue
						}
						if c.ast.fn_data(value_expr).foreign_lib == '' {
							// The ident refers to a top level fn decl in the AST - compile it...
							c.compile_top_level_fn(c.ast, stmt.data.decl.value)
							return
						}
					}
					break
				}
			}
		}
		// TODO: is this optimal?
		// A module function may reference a builtin free function (e.g. `eprint`) and builtin fns are injected into the
		// program AST, not the module's ...
		if c.compile_module_fn_ref(var_ident) {
			return
		}
		c.error('resolving of "${var_ident}" failed: ${err.msg()}'@error,
			pos:     expr.pos
			details: c.make_declare_help_details()
		)
		return
	}
	c.load_symbol(symbol)
}

fn (c &Compiler) assign_expr(expr ast.Expr) {
	operator :: expr.data.infix.operator
	if operator.kind != .assign {
		c.error('only "=" allowed in assignment expressions, got "${operator.kind}"'@error,
			pos: operator.pos
		)
		return
	}
	// `_ = <right expr>` eval and discard
	left := c.ast.expr(expr.data.infix.left)
	if left.kind == .ident && left.data.ident.value == w.c_ignore_ident {
		c.expr(expr.data.infix.right)
		c.emit_op(.pop)
		return
	}
	// emit operations for the ident / accessor
	c.expr(expr.data.infix.left)

	// TODO: (/start) these lookups and checks for const / declared is very slow, they should be done in a
	// CAT check step beforehand somehow or alternatively by using a ".get_global_const" (so we know it is a const)
	// - also track declarations?!

	// Check that c.i_last_op is a valid access also (for undefined/first variables)
	if u32(c.i_last_op) >= c.code_end() {
		c.error('can not assign to undeclared variable',
			pos:     operator.pos
			details: c.make_declare_help_details()
		)
		return
	}

	op_code := bytecode.OpCode(c.fun.chunk.code[c.i_last_op])

	union_field_type := types.Prim.unknown
	if op_code == .reinterpret {
		union_field_type = types.Prim(c.fun.chunk.code[c.i_last_op + 1])
		c.remove_last_op()
		c.i_last_op = c.i_prev_op
		op_code = bytecode.OpCode(c.fun.chunk.code[c.i_last_op])
	}

	if op_code == .load {
		type_id := c.fun.chunk.read_u16_from(c.i_last_op + 1)
		c.remove_last_op()
		c.expr(expr.data.infix.right)
		if union_field_type != .unknown {
			c.emit_op_byte(.cast, u8(union_field_type))
			c.emit_byte(0)
		}
		c.emit_op_short(.store, type_id)
		return
	}

	// handles `context = <expr>` (full context replacement)
	if op_code == .get_context {
		// TODO: should only be allowed for internals - probably needs a checker check
		c.expr(expr.data.infix.right)
		c.emit_op_short(.store, c.context_type_id())
		return
	}

	// handles assign of FFI variables `<$foreign ident> = <expr>`
	if op_code == .read_ffi_var {
		const_idx := c.fun.chunk.read_u32_from(c.i_last_op + 1)
		c.remove_last_op()
		c.expr(expr.data.infix.right)
		c.emit_op_u32(.write_ffi_var, const_idx)
		return
	}

	if op_code == .get_free {
		free_index := c.fun.chunk.code[c.i_last_op + 1]
		c.remove_last_op()
		c.expr(expr.data.infix.right)
		c.emit_op_byte(.set_free, free_index)
		return
	}

	if op_code != .get_global && op_code != .get_local {
		c.error('Unexpected OpCode (op_code == ${op_code})'@error,
			pos:     operator.pos
			details: c.make_declare_help_details()
		)
		return
	}
	assert bytecode.instruction_operands(op_code) == 2

	// Retrieve the global index sat by the emitted `get_global/get_local` OpCode
	global_index := c.fun.chunk.read_u16_from(c.i_last_op + 1)
	// ident := c.fun.chunk.constants[global_index] as string
	// if sym := c.lookup_var(ident) {
	//      if sym.is_const {
	// 			c.error('variable "${ident}" is already defined as constant', pos: expr.operator.pos())
	// 			return
	//      }
	// }
	// dump(ident)

	// for sym in c.symbols {
	// 	if sym.index == global_index && sym.is_const == true {
	// 		c.error('can not assign to const value "${ident}". Use `:=` to declare a variable mutable',
	// 			pos: expr.operator.pos()
	// 		)
	// 		return
	// 	}
	// }
	// TODO: (/end)

	if op_code == .get_local {
		if type_id := c.ref_params[global_index] {
			c.expr(expr.data.infix.right)
			c.emit_op_short(.store, type_id)
			return
		}
	}

	// Remove the get_global/get_local emitted by c.expr(expr.left) above it is only needed
	// to determine the variable index, not to push a runtime value.
	c.remove_last_op()

	// emit operations for the value
	c.expr(expr.data.infix.right)
	//
	if op_code == .get_global {
		c.emit_op_short(.set_global, global_index)
	} else if op_code == .get_local {
		c.emit_op_short(.set_local, global_index)
	} else {
		panic('unsupported OpCode ${op_code}')
	}
}

fn (c &Compiler) union_or_struct_init_expr(expr ast.Expr) {
	sie :: expr.data.struct_ini
	// TODO: this should ideally be statically checked in a CAT check step
	assert sie.kvs.len <= w.c_max_struct_fields
	ident := sie.value
	// TODO: this should ideally be statically checked in a CAT check step
	kind_str :: if sie.is_union { 'union' } else { 'struct' }
	mfacts := c.facts()
	init_type :: c.facts().find_type_or_error(ident, sie.origin_scope_id, skip_fns: true) or {
		c.error('(${@code.file}:${@code.line}) resolving of ${kind_str} "${ident}" in scope "${sie.origin_scope_id}" failed: ${err.msg()}'@error,
			pos:     expr.pos
			details: c.make_declare_help_details()
		)
		return
	}
	resolved_init := mfacts.resolve_type(init_type.tid, sie.origin_scope_id, ptr: false, alias: true, nested: true)
	type_id := c.rt_type_id(resolved_init, sie.origin_scope_id)
	if type_id == u16(bytecode.c_rt_none) {
		c.error('(${@code.file}:${@code.line}) could not describe ${kind_str} "${ident}" at runtime'@error,
			pos: expr.pos
		)
		return
	}

	c.emit_aggregate_storage(type_id)
	for kv_pair in sie.kvs {
		key_ident := c.ast.expr(kv_pair.key).data.ident.value
		c.emit_op(.dup)
		field_tid := c.emit_field_addr(type_id, key_ident, expr.pos)
		c.expr(kv_pair.value)
		if sie.is_union {
			ft := c.rt_types().get(field_tid)
			if ft.kind == .prim && ft.prim != .bool {
				c.emit_op_byte(.cast, u8(ft.prim))
				c.emit_byte(0)
			}
		}
		c.emit_op_short(.store, field_tid)
	}
	// NOTE: see `Compiler` `decl_stmt` for handling of `expr.methods`
	c.emit_op_short(.load, type_id)
}

fn (c &Compiler) method_scope_id_of(scope string, type_ident string, method string) string {
	return c.facts().intern('${scope}.${type_ident}.${method}'@(c.facts().allocator))
}

fn (c &Compiler) member_expr(expr ast.Expr, id ast.ExprId) {
	ident := expr.data.ident.value
	ts := c.types_reg()
	if access := c.facts().access_table.access_of(c.ast.scope_id, id) {
		match access.kind {
			.field {
				c.expr(expr.data.ident.left)
				base_tid := c.base_type_id(expr.data.ident.left, expr.data.ident.scope_id)
				if !c.emit_field_read(base_tid, ident, expr.pos) {
					c.error('(${@code.file}:${@code.line}) "${c.rt_types().get(base_tid).ident}" has no field "${ident}" (left is a ${c.ast.expr(expr.data.ident.left).kind})'@error,
						pos: expr.pos
					)
					return
				}
				if access.reinterpret_type != .unknown {
					c.emit_op_byte(.reinterpret, u8(access.reinterpret_type))
				}
				return
			}
			.method {
				c.emit_method_global(access.method_scope_id, expr.pos)
				return
			}
			.enum_value {
				c.emit_enum_constant(access.enum_ident, access.type_scope_id, access.enum_value)
				return
			}
			else {
				panic('(${@code.file}:${@code.line}) unexpected access.kind ${access.kind} at "${ident}"')
			}
		}
	}
	ungrouped_left := expr.data.ident.left
	for {
		ungrouped_expr :: c.ast.expr(ungrouped_left)
		if ungrouped_expr.kind == .group {
			ungrouped_left = ungrouped_expr.data.group.left
		} else {
			break
		}
	}
	left_expr := c.ast.expr(ungrouped_left)
	scope_id := expr.data.ident.scope_id
	if left_expr.kind == .context_expr {
		// Look up the Context struct type to distinguish fields from methods
		type_found := c.facts().find_type_or_error(w.c_builtin_context_ident, w.c_global_ident) or {
			// Fallback. Assume field access ...
			c.emit_context_field(ident, expr.pos)
			return
		}
		type_opt := type_found.tid
		if ts.kind_of(type_opt) == .struct_type {
			if ts.has_field(type_opt, ident) {
				c.emit_context_field(ident, expr.pos)
			} else {
				c.emit_method_global(c.method_scope_id_of(type_found.scope_name, w.c_builtin_context_ident, ident), expr.pos)
			}
		} else {
			c.emit_context_field(ident, expr.pos)
		}
	} else if left_expr.kind == .ident {
		ident_left := left_expr.data.ident.value
		r := c.facts().find_object(ident_left, scope_id, skip_type_scopes: true)
		if r.found() {
			obj_type := c.facts().object_tid(r, facts.FindConfig{})
			obj_rec :: ts.get(obj_type)
			obj_base := ts.with_refs(obj_type, 0)
			obj_base_kind := ts.kind_of(obj_base)
			if obj_rec.refs > 0 && obj_base_kind == .fixed_array {
				c.emit_fixed_array_member(obj_base, true, expr, ident)
			} else if obj_rec.refs > 0 && obj_base_kind == .alias_type {
				c.emit_alias_member(obj_base, expr, ident)
			} else if obj_rec.refs > 0 && obj_base_kind == .array {
				c.emit_array_member(obj_base, expr, ident)
			} else if obj_rec.refs > 0 {
				inner_found :: c.facts().find_type_or_error(ts.ident(obj_base), scope_id) or {
					panic('(${@code.file}:${@code.line}) could not resolve referenced inner type "${ts.ident(obj_base)}": ${err.msg()}')
				}
				inner_resolved := inner_found.tid
				resolved_scope := inner_found.scope_name
				irec :: ts.get(inner_resolved)
				match irec.kind {
					.struct_type, .union_type {
						if ts.has_field(inner_resolved, ident) {
							c.emit_member_field_access(expr, ident)
						} else {
							c.emit_method_global(c.method_scope_id_of(resolved_scope, irec.data.st.ident, ident), expr.pos)
						}
					}
					.enum_type {
						if ts.has_field(inner_resolved, ident) {
							c.emit_enum_value(inner_resolved, ts.enum_field_value(inner_resolved, ident))
						} else {
							c.emit_method_global(c.method_scope_id_of(resolved_scope, irec.data.en.ident, ident), expr.pos)
						}
					}
					.alias_type {
						c.emit_alias_member(inner_resolved, expr, ident)
					}
					else {
						method_scope_id := c.method_scope_id_of(w.c_global_ident, ts.method_receiver_ident(obj_type), ident)
						if !c.try_emit_method_global(method_scope_id, expr.pos) {
							pointee :: ts.ident(obj_base)
							c.error('member access `.${ident}` on a pointer to `${pointee}` is not supported'@error,
								pos: expr.pos
							)
						}
					}
				}
			} else if obj_rec.kind == .struct_type || obj_rec.kind == .union_type {
				obj_type_ident := ts.ident(obj_type)
				has_field := ts.has_field(obj_type, ident)
				if has_field {
					// Field: load the struct/union instance, push member name, get field
					c.emit_member_field_access(expr, ident)
				} else {
					// Method: emit get_global with the stored global index directly
					struct_found :: c.facts().find_type_or_error(obj_type_ident, scope_id, module_scopes: true) or {
						c.error('(${@code.file}:${@code.line}) could not find type "${obj_type_ident}": ${err.msg()}'@error,
							pos: expr.pos
						)
						return
					}
					c.emit_method_global(c.method_scope_id_of(struct_found.scope_name, obj_type_ident, ident), expr.pos)
				}
			} else if obj_rec.kind == .enum_type {
				if ts.has_field(obj_type, ident) {
					// Enum field: emit Enum constant
					c.emit_enum_value(obj_type, ts.enum_field_value(obj_type, ident))
				} else {
					// Method: same pattern as struct methods
					enum_found :: c.facts().find_type_or_error(obj_rec.data.en.ident, scope_id, module_scopes: true) or {
						c.error('(${@code.file}:${@code.line}) could not find enum type "${obj_rec.data.en.ident}": ${err.msg()}'@error,
							pos: expr.pos
						)
						return
					}
					c.emit_method_global(c.method_scope_id_of(enum_found.scope_name, obj_rec.data.en.ident, ident), expr.pos)
				}
			} else if obj_rec.kind == .tref {
				// Variable whose type is a TRef - resolve to actual type
				tref_found :: c.facts().find_type_or_error(obj_rec.data.type_name.ident, scope_id) or {
					panic('(${@code.file}:${@code.line}) could not resolve TRef "${obj_rec.data.type_name.ident}": ${err.msg()}')
				}
				resolved_type := tref_found.tid
				resolved_scope := tref_found.scope_name
				rrec :: ts.get(resolved_type)
				if rrec.kind == .alias_type {
					c.emit_alias_member(resolved_type, expr, ident)
					return
				}
				if rrec.kind == .struct_type || rrec.kind == .union_type {
					resolved_ident := rrec.data.st.ident
					has_field := ts.has_field(resolved_type, ident)
					if has_field {
						c.emit_member_field_access(expr, ident)
					} else {
						c.emit_method_global(c.method_scope_id_of(resolved_scope, resolved_ident, ident), expr.pos)
					}
				} else if rrec.kind == .enum_type {
					if ts.has_field(resolved_type, ident) {
						c.emit_enum_value(resolved_type, ts.enum_field_value(resolved_type, ident))
					} else {
						c.emit_method_global(c.method_scope_id_of(resolved_scope, rrec.data.en.ident, ident), expr.pos)
					}
				} else {
					panic('(${@code.file}:${@code.line}) expected struct, union or enum type for TRef "${obj_rec.data.type_name.ident}" but got "${rrec.kind}"')
				}
			} else if obj_rec.kind == .fixed_array {
				c.emit_fixed_array_member(obj_type, false, expr, ident)
			} else if obj_rec.kind == .array {
				c.emit_array_member(obj_type, expr, ident)
			} else if obj_rec.kind == .map_type {
				// Look up user methods on `#[K]V` first (registered at `<scope>.#[K]V.<m>`),
				// then fall back to the builtin `map` struct's fields/methods.
				if !c.try_emit_user_map_method(scope_id, ts.ident(obj_type), ident, expr.pos) {
					map_found :: c.facts().find_type_or_error(w.c_builtin_map_ident, w.c_global_ident) or {
						panic('(${@code.file}:${@code.line}) could not find builtin "map" type: ${err.msg()}')
					}
					if ts.kind_of(map_found.tid) == .struct_type {
						if ts.has_field(map_found.tid, ident) {
							c.emit_member_field_access(expr, ident)
						} else {
							c.emit_method_global(c.method_scope_id_of(map_found.scope_name, w.c_builtin_map_ident, ident), expr.pos)
						}
					} else {
						panic('(${@code.file}:${@code.line}) builtin "map" should be a struct type')
					}
				}
			} else if obj_rec.kind == .alias_type {
				c.emit_alias_member(obj_type, expr, ident)
			} else if obj_rec.kind == .string_type {
				// String type: resolve fields/methods against the builtin `string` struct
				string_found :: c.facts().find_type_or_error(w.c_builtin_string_ident, w.c_global_ident) or {
					c.error('(${@code.file}:${@code.line}) could not find builtin "${w.c_builtin_string_ident}" type: ${err.msg()}'@error,
						pos: expr.pos
					)
					return
				}
				if ts.kind_of(string_found.tid) == .struct_type {
					if ts.has_field(string_found.tid, ident) {
						c.emit_member_field_access(expr, ident)
					} else {
						c.emit_method_global(c.method_scope_id_of(string_found.scope_name, w.c_builtin_string_ident, ident), expr.pos)
					}
				} else {
					c.error('(${@code.file}:${@code.line}) builtin "${w.c_builtin_string_ident}" should be a struct type'@error,
						pos: expr.pos
					)
				}
			} else if obj_rec.kind == .rune_type {
				rune_found :: c.facts().find_type_or_error(w.c_builtin_rune_ident, w.c_global_ident) or {
					c.error('(${@code.file}:${@code.line}) could not find builtin "${w.c_builtin_rune_ident}" type: ${err.msg()}'@error,
						pos: expr.pos
					)
					return
				}
				c.emit_method_global(c.method_scope_id_of(rune_found.scope_name, w.c_builtin_rune_ident, ident), expr.pos)
			} else if obj_rec.kind == .primitive {
				c.emit_method_global(c.method_scope_id_of(w.c_global_ident, ts.ident(obj_type), ident), expr.pos)
			} else {
				panic('(${@code.file}:${@code.line}) expected struct, union, enum, array or string type for ("${ident_left}" left hand side) of member ${ident} but got "${obj_rec.kind}"')
			}
		} else {
			if module_ast := c.facts().module_ast_of(ident_left, scope_id) {
				module_id := module_ast.scope_id
				m_obj := c.facts().find_object(ident, module_id)
				if m_obj.found() {
					found := false
					for mod_stmt_id in module_ast.body {
						mod_stmt :: module_ast.stmt(mod_stmt_id)
						if mod_stmt.kind == .decl {
							if mod_stmt.data.decl.ident == ident {
								mod_value := module_ast.expr(mod_stmt.data.decl.value)
								if mod_value.kind == .fn_expr && !module_ast.fn_data(mod_value).is_method
									&& module_ast.fn_data(mod_value).foreign_lib == '' {
									if c.try_emit_method_global(ast.fn_scope_id(ts, module_ast.fn_data(mod_value)), expr.pos) {
										return
									}
								} else if mod_value.kind != .fn_expr {
									resolved := true
									scoped_ident := '${module_id}.${ident}'
									sym := c.resolve_var(scoped_ident, globals_only: true) or {
										resolved = false
										Symbol{}
									}
									context.@allocator.free(scoped_ident.str)
									if resolved {
										c.load_symbol(sym)
										return
									}
								}
								c.compile_top_level_fn(module_ast, mod_stmt.data.decl.value)
								found = true
								return
							}
						}
					}
					if !found {
						panic('(${@code.file}:${@code.line}) looking up "${ident}" expression in module ${ident_left} failed (scope ${scope_id}, line ${expr.pos.line}). Nothing found. This should not happen')
					}
				}
			}
			panic('(${@code.file}:${@code.line}) could not find type of "${ident_left}.${ident}" ("${ident_left}" left hand side) of member ${ident} at ${scope_id}.
This can happen if "${ident_left}" is a module, figure out how far we can do comptime replacements in the CAT comptime step
or how much can be done at run time...')
		}
	} else if left_expr.kind == .member {
		// Check for mod.Enum.field pattern (also `alias` to `enum` `mod.AliasToEnum.field`)
		leftmost :: c.ast.expr(c.ast.left_most(expr.data.ident.left))
		if leftmost.kind == .ident {
			module_alias := leftmost.data.ident.value
			enum_type_name := left_expr.data.ident.value
			if module_ast := c.facts().module_ast_of(module_alias, leftmost.data.ident.scope_id) {
				module_scope_id := module_ast.scope_id
				type_obj := c.find_type(enum_type_name, module_scope_id)
				if type_obj > 0 {
					resolved := c.facts().resolve_type(type_obj, module_scope_id, alias: true)
					if ts.kind_of(resolved) == .enum_type {
						if ts.has_field(resolved, ident) {
							c.emit_enum_value(resolved, ts.enum_field_value(resolved, ident))
							return
						}
					}
				}
			}
		}
		if expr.data.ident.left == c.cur_callee_receiver {
			c.emit_injected_receiver_method(expr, ident)
			return
		}
		// Fallback of nested struct member access (e.g. `o.inner.value`)
		c.emit_member_field_access(expr, ident)
	} else if left_expr.kind == .call {
		callee_expr := c.ast.expr(left_expr.data.call.left)
		if callee_expr.kind == .ident {
			fn_type := c.find_type(callee_expr.data.ident.value, scope_id)
			if fn_type > 0 {
				if ts.kind_of(fn_type) == .fn_type {
					c.emit_call_result_member(fn_type, callee_expr.data.ident.value, expr, ident)
					return
				}
			}
		} else if callee_expr.kind == .member {
			if fn_type := c.module_fn_type(callee_expr) {
				// `mod.fn(...).<ident>`
				c.emit_call_result_member(fn_type, callee_expr.data.ident.value, expr, ident)
				return
			}
			// `recv.method(...).<ident>`
			if fn_type := c.infer.resolve_method_fn_type(c.ast, scope_id, callee_expr) {
				c.emit_call_result_member(fn_type, callee_expr.data.ident.value, expr, ident)
				return
			}
		}
		fn_name := c.facts().call_expr_fn_name(c.ast, left_expr)
		if fn_type := c.callee_fn_value_type(callee_expr, scope_id) {
			// variable or struct field containing a function. For example: `x` in `fn f() {}; x := f`
			c.emit_call_result_member(fn_type, fn_name, expr, ident)
			return
		}
		c.error('(${@code.file}:${@code.line}) could not resolve return type of call "${fn_name}(...)" for member access on "${ident}"'@error,
			pos: expr.pos
		)
	} else if left_expr.kind == .basic_lit {
		prim_ident := match left_expr.data.lit.lit_kind {
			.rune { w.c_builtin_rune_ident }
			.string { w.c_builtin_string_ident }
			.bool { w.c_builtin_bool_ident }
			.integer { w.c_builtin_int_ident }
			.float { w.c_builtin_f64_ident }
			else { '' }
		}
		if prim_ident == '' {
			c.error('(${@code.file}:${@code.line}) member access on literal of kind ${left_expr.data.lit.lit_kind} is not supported'@error,
				pos: expr.pos
			)
			return
		}
		method_scope := w.c_global_ident
		if left_expr.data.lit.lit_kind == .rune || left_expr.data.lit.lit_kind == .string {
			prim_found :: c.facts().find_type_or_error(prim_ident, scope_id) or {
				c.error('(${@code.file}:${@code.line}) could not find builtin "${prim_ident}" type: ${err.msg()}'@error,
					pos: expr.pos
				)
				return
			}
			method_scope = prim_found.scope_name
		}
		c.emit_method_global(c.method_scope_id_of(method_scope, prim_ident, ident), expr.pos)
	} else if left_expr.kind == .index {
		// `arr[i].field`
		c.emit_member_field_access(expr, ident)
	} else if left_expr.kind == .struct_init {
		// `Struct{...}.field` / `Struct{...}.method`
		type_ident := left_expr.data.struct_ini.value
		type_found :: c.facts().find_type_or_error(type_ident, scope_id, module_scopes: true) or {
			c.error('(${@code.file}:${@code.line}) could not find type "${type_ident}": ${err.msg()}'@error,
				pos: expr.pos
			)
			return
		}
		tk :: ts.kind_of(type_found.tid)
		has_field :: (tk == .struct_type || tk == .union_type) && ts.has_field(type_found.tid, ident)
		if has_field {
			c.emit_member_field_access(expr, ident)
		} else {
			c.emit_method_global(c.method_scope_id_of(type_found.scope_name, type_ident, ident), expr.pos)
		}
	} else if left_expr.kind == .cast_expr {
		// `int(expr).method()`
		target := ts.unwrap_alias(left_expr.data.group.tid)
		if ts.kind_of(target) == .primitive && !ts.is_ref(target) {
			c.emit_method_global(c.method_scope_id_of(w.c_global_ident, ts.ident(target), ident), expr.pos)
		} else {
			panic('(${@code.file}:${@code.line}) member access on cast to "${ts.ident(left_expr.data.group.tid)}" is not supported')
		}
	} else {
		// field of the value type of any other left side, like `(*p).field` or a call result
		c.expr(expr.data.ident.left)
		base_tid := c.base_type_id(expr.data.ident.left, scope_id)
		if base_tid != u16(bytecode.c_rt_none) && c.emit_field_read(base_tid, ident, expr.pos) {
			return
		}
		panic('(${@code.file}:${@code.line}) unexpected type "${left_expr.kind}" of left hand side of `MemberExpr` of member ${ident}')
	}
}

fn (c &Compiler) cast_expr(expr ast.Expr) {
	ts := c.types_reg()
	if enum_value := c.const_enum_cast_value(expr) {
		c.emit_enum_value(enum_value.enum_type, enum_value.value)
		return
	}
	if sig := c.c_callback_sig(expr) {
		c.expr(expr.data.group.left)
		index := c.fun.chunk.add_constant(c.memory().string_value(sig))
		c.emit_op_u32(.c_callback, u32(index))
		return
	}
	c.expr(expr.data.group.left)
	target := ts.unwrap_alias(expr.data.group.tid)
	trec :: ts.get(target)
	if trec.kind == .fn_type && trec.refs == 0 && trec.data.fnt.is_c_abi {
		// `@[c_abi]` C function pointer (no `context`)
		c.emit_op_byte(.cast, u8(types.Prim.unknown))
		c.emit_byte(1)
	} else if trec.refs > 0 {
		// `&Type(x)`
		pointee := ts.with_refs(target, trec.refs - 1)
		prec := ts.get(pointee)
		if prec.kind == .primitive && prec.refs == 0 && prec.data.prim.prim.is_typed() {
			c.emit_op_byte(.cast, u8(prec.data.prim.prim))
			c.emit_byte(1)
		} else if prec.kind == .void_type {
			// `&void(x)`
			c.emit_op_byte(.cast, u8(types.Prim.unknown))
			c.emit_byte(1)
		}
	} else if trec.kind == .primitive {
		c.emit_op_byte(.cast, u8(trec.data.prim.prim))
		c.emit_byte(0)
	} else if trec.kind == .fn_type && trec.refs == 0 {
		// `FnAlias(f)`
	} else {
		c.error('(${@code.file}:${@code.line}) cast to type "${ts.ident(expr.data.group.tid)}" is not supported'@error,
			pos: expr.pos
		)
	}
}

// c_callback_sig returns the C signature of a W function cast to a pointer (a C callback), or `none`.
// See also: `bytecode.c_callback_ptr`
fn (c &Compiler) c_callback_sig(expr ast.Expr) ?string {
	ts := c.types_reg()
	if ts.get(ts.unwrap_alias(expr.data.group.tid)).refs == 0 {
		return none
	}
	inner := c.ast.expr(expr.data.group.left)
	ft := types.TypeId(0)
	type_scope_id := inner.data.ident.scope_id
	if inner.kind == .member {
		access := c.facts().access_table.access_of(c.ast.scope_id, expr.data.group.left) or { return none }
		if access.kind != .method {
			return none
		}
		type_scope_id = facts.parent_scope_id(access.method_scope_id)
		ft = c.facts().find_fn_tid(access.method_scope_id.all_after_last('.'), type_scope_id)
		if ft <= 0 {
			return none
		}
	} else if inner.kind == .ident {
		ft = c.infer.infer_type_of_expr(c.ast, inner.data.ident.scope_id, inner) or { return none }
	} else {
		return none
	}
	frec :: ts.get(ft)
	if frec.kind != .fn_type || frec.refs > 0 || frec.data.fnt.is_c_abi {
		return none
	}
	sig := []u8{cap: frec.data.fnt.params.len + 1, @allocator: c.config.allocator}
	if frec.data.fnt.return_type != 0 {
		sig << c.c_callback_sig_byte(frec.data.fnt.return_type, type_scope_id, inner) or { return none }
	} else {
		sig << u8(types.Prim.unknown)
	}
	for p in frec.data.fnt.params {
		sig << c.c_callback_sig_byte(p.tid, type_scope_id, inner) or { return none }
	}
	return sig.bytestr(c.config.allocator)
}

// c_callback_sig_byte returns the `c_callback` signature byte of `t` declared in `type_scope_id`.
fn (c &Compiler) c_callback_sig_byte(t types.TypeId, type_scope_id string, ident ast.Expr) ?u8 {
	ts := c.types_reg()
	rec := ts.get(ts.unwrap_alias(resolve_type_ref(c.facts(), t, type_scope_id)))
	if rec.refs > 0 {
		return bytecode.c_callback_ptr
	}
	if rec.kind == .primitive && rec.data.prim.prim.is_typed() {
		return u8(rec.data.prim.prim)
	}
	if rec.kind == .enum_type {
		return u8(rec.data.en.as_prim)
	}
	c.error('(${@code.file}:${@code.line}) `${ident.data.ident.value}` can not be a C callback, `${ts.ident(t)}` is not a primitive, an enum or a reference'@error,
		pos: ident.pos
	)
	return none
}

fn (c &Compiler) call_ident_expr(expr ast.Expr, callee ast.Expr) {
	call :: expr.data.call
	arg_count := call.exprs.len
	ts := c.types_reg()
	ident := callee.data.ident.value
	ident_type := c.find_type(ident, callee.data.ident.scope_id)
	if ident_type > 0 {
		unwrapped_type := ts.unwrap_alias(ident_type)
		if ts.kind_of(unwrapped_type) != .fn_type {
			c.error('(${@code.file}:${@code.line}) expected "${ident}" to be of type "FnType", but got "${ts.kind_of(ident_type)}"'@error,
				pos: callee.pos
			)
			return
		}
		fn_type := unwrapped_type
		if ts.get(fn_type).data.fnt.foreign.type != 0 {
			resolved_fn := c.facts().resolve_type(fn_type, call.scope_id, ptr: false, alias: true, nested: true)
			ffi_fn := bytecode.ffi_symbol_make_fn(ts, ident, resolved_fn)
			for arg_expr in call.exprs {
				c.expr(arg_expr)
			}
			c.emit_call_ffi(ffi_fn, arg_count)
			return
		}
	}
	// TODO: figure out if this logic can stay or if types are too incomplete in some cases:
	// c.error('(${@FILE_LINE}) could not find type for "${ident}" call: ${err.msg()}',
	// 	pos: callee.pos
	// )

	c.compile_callee(expr)
	c.emit_args(expr)
	c.emit_call(expr, arg_count)
	c.emit_call_option_result_handling(expr)
}

struct ConstEnumCastValueRetRes {
	enum_type types.TypeId
	value     i64
}
