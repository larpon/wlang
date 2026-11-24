// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.facts
$import w.types
$import w.bytecode

// type_id_of_ident returns the runtime type id of the type declared as `ident` in `scope_id`.
fn (c &Compiler) type_id_of_ident(ident string, scope_id string) ?u16 {
	if ident == '' {
		return none
	}
	key := if scope_id == '' { w.c_global_ident } else { scope_id }
	found := c.find_type(ident, key)
	if found > 0 {
		return c.rt_type_id(found, key)
	}
	return none
}

// emit_unwrap_to_type unwraps `&`s until the type itself is encountered, emitting a `load` for every extra level of indirection.
// emit_unwrap_to_type returns the type's type id. The address of the type should be left on the stack.
fn (c &Compiler) emit_unwrap_to_type(base_tid u16) u16 {
	tid := base_tid
	for {
		rt :: c.rt_types().get(tid)
		if rt.kind != .ptr {
			return tid
		}
		inner :: c.rt_types().get(rt.elem)
		if inner.kind != .ptr {
			// Pointer value *is* the address of the type
			return rt.elem
		}
		// `&&T` read inner pointer to get to the type
		c.emit_op_short(.load, rt.elem)
		tid = rt.elem
	}
	return tid
}

// emit_move_slot_to_storage emits a move operation for a value that was just written to `symbol`'s slot (to move into the `symbol`s storage).
fn (c &Compiler) emit_move_slot_to_storage(symbol Symbol, pos w.Pos) {
	if !symbol.in_data {
		return
	}
	c.emit_addr_of_symbol(symbol, pos)
	if symbol.scope == .global {
		c.emit_op_short(.get_global, u16(symbol.index))
	} else {
		c.emit_op_short(.get_local, u16(symbol.index))
	}
	c.emit_op_short(.store, symbol.type_id)
}

// emit_field_read reads member `ident` of the type whose address is on the stack.
// emit_field_read returns `false` if `ident` is not a field (caller can try a method instead).
fn (c &Compiler) emit_field_read(base_tid u16, ident string, pos w.Pos) bool {
	unwrapped_tid := c.emit_unwrap_to_type(base_tid)
	rt := c.rt_types().get(unwrapped_tid)
	if rt.kind == .fixed_array {
		if ident != w.c_array_len_field {
			return false
		}
		// A fixed array's length is part of its type so address is not needed
		c.emit_op(.pop)
		c.emit_constant(int(rt.len))
		return true
	}
	field :: rt.field(ident) or { return false }
	if field.offset != 0 {
		c.emit_op_u32(.field, field.offset)
	}
	c.emit_op_short(.load, field.type_id)
	return true
}

// emit_field_addr emit operation to turn address on the stack into an address field `ident`.
// emit_field_addr returns the field's runtime type id.
fn (c &Compiler) emit_field_addr(base_tid u16, ident string, pos w.Pos) u16 {
	unwrapped_tid := c.emit_unwrap_to_type(base_tid)
	rt := c.rt_types().get(unwrapped_tid)
	field :: rt.field(ident) or {
		c.error('(${@code.file}:${@code.line}) "${rt.ident}" has no field "${ident}"'@error, pos: pos)
		return u16(bytecode.c_rt_none)
	}
	if field.offset != 0 {
		c.emit_op_u32(.field, field.offset)
	}
	return field.type_id
}

// emit_aggregate_storage reserves per site frame storage for an aggregate of `type_id`.
fn (c &Compiler) emit_aggregate_storage(type_id u16) u32 {
	offset := c.alloc_frame_data_for(type_id)
	size := c.rt_types().get(type_id).size
	c.emit_op_u32(.zero, offset)
	c.emit_u32(size)
	c.emit_op_u32(.frame_addr, offset)
	return offset
}

// context_type_id returns the runtime type id of the builtin `context` type.
fn (c &Compiler) context_type_id() u16 {
	return c.type_id_of_ident(w.c_builtin_context_ident, w.c_global_ident) or { u16(bytecode.c_rt_none) }
}

// emit_call emits a call.
fn (c &Compiler) emit_call(expr ast.Expr, arg_count int) {
	size := u32(0)
	align := u32(1)
	ret_tid := c.call_return_type_id(expr)
	if ret_tid != u16(bytecode.c_rt_none) && c.is_aggregate_type(ret_tid) {
		rt :: c.rt_types().get(ret_tid)
		size = rt.size
		align = rt.align
	}
	if expr.data.call.propagate != .none || expr.data.call.or_block != ast.c_nothing {
		// A call can fail and an `IError` returned, so there has to be room ...
		if err_tid := c.type_id_of_ident(w.c_builtin_ierror_ident, w.c_global_ident) {
			err_rt :: c.rt_types().get(err_tid)
			if err_rt.size > size {
				size = err_rt.size
			}
			if err_rt.align > align {
				align = err_rt.align
			}
		}
	}
	dest_offset := u32(0)
	if size > 0 {
		dest_offset = c.alloc_frame_data(size, align)
	}
	c.emit_op_byte(.call, u8(arg_count))
	c.emit_u32(dest_offset)
}

// variadic_param_type returns the type of the variadic parameter `ident ...T`.
// NOTE: CAT rewrites these as fixed arrays (see also `cgen`'s fixed array "view").
fn (c &Compiler) variadic_param_type(param types.ParamRec) types.TypeId {
	if !param.is_variadic {
		return param.tid
	}
	ts := c.types_reg()
	base := ts.unwrap_alias(param.tid)
	if ts.kind_of(base) == .fixed_array {
		return ts.add_array(ts.get(base).data.fa.value_type)
	}
	return param.tid
}

// call_param_types returns the parameter types of `expr`'s callee, or an empty list.
fn (c &Compiler) call_param_types(expr ast.Expr) []types.TypeId {
	scope := if expr.data.call.scope_id != '' { expr.data.call.scope_id } else { c.ast.scope_id }
	callee := c.ast.expr(expr.data.call.left)
	if callee.kind == .ident {
		fn_type := c.find_type(callee.data.ident.value, scope)
		if fn_type > 0 {
			if c.types_reg().get(fn_type).kind == .fn_type {
				return c.fn_param_types(fn_type)
			}
		}
		return []types.TypeId{@allocator: c.config.allocator}
	}
	if callee.kind == .member {
		if fn_type := c.infer.resolve_method_fn_type(c.ast, scope, callee) {
			return c.fn_param_types(fn_type)
		}
		if fn_type := c.module_fn_type(callee) {
			return c.fn_param_types(fn_type)
		}
	}
	return []types.TypeId{@allocator: c.config.allocator}
}

// module_fn_type returns the type of the function a `<module>.<fn>`.
fn (c &Compiler) module_fn_type(callee ast.Expr) ?types.TypeId {
	left :: c.ast.expr(callee.data.ident.left)
	if left.kind != .ident {
		return none
	}
	module_ast :: c.facts().module_ast_of(left.data.ident.value, left.data.ident.scope_id) or { return none }
	key := module_ast.scope_id
	found := c.find_type(callee.data.ident.value, key)
	if found <= 0 {
		return none
	}
	resolved := c.facts().resolve_type(found, key, ptr: false, alias: true, nested: true)
	if c.types_reg().get(resolved).kind == .fn_type {
		return resolved
	}
	return none
}

// emit_args emits `expr`'s call arguments.
fn (c &Compiler) emit_args(expr ast.Expr) {
	params := c.call_param_types(expr)
	scope := if expr.data.call.scope_id != '' { expr.data.call.scope_id } else { c.ast.scope_id }
	for i, arg_expr in expr.data.call.exprs {
		if i < params.len && c.emit_array_view_arg(arg_expr, params[i], scope) {
			continue
		}
		c.expr(arg_expr)
		if i < params.len && c.is_array_or_map_ref_arg(arg_expr, params[i], scope) {
			// a `&[]T` or `&#[K]V` argument of a `[]T` or `#[K]V` parameter passes the header it points to
			c.emit_load_pointee(arg_expr, scope)
		}
	}
	params.free()
}

// is_array_or_map_ref_arg returns `true` if `arg` is `&[]T` or `&#[K]V` and `param_type` is `[]T` or `#[K]V`.
fn (c &Compiler) is_array_or_map_ref_arg(arg ast.ExprId, param_type types.TypeId, scope string) bool {
	ts := c.types_reg()
	param := c.facts().resolve_type(param_type, scope, ptr: false, alias: true, nested: true)
	param_kind :: ts.kind_of(param)
	if (param_kind != .array && param_kind != .map_type) || ts.is_ref(param) {
		return false
	}
	arg_type := c.infer.infer_type_of_expr(c.ast, scope, c.ast.expr(arg)) or { return false }
	resolved_arg := c.facts().resolve_type(arg_type, scope, ptr: false, alias: true, nested: true)
	return ts.refs(resolved_arg) == 1 && ts.kind_of(resolved_arg) == param_kind
}

// emit_array_view_arg emits `arg` as an `array` type (over fixed array's elements)
// emit_array_view_arg returns `true` if it did the array switch-a-roo.
fn (c &Compiler) emit_array_view_arg(arg ast.ExprId, param_type types.TypeId, scope string) bool {
	ts := c.types_reg()
	param := c.facts().resolve_type(param_type, scope, ptr: false, alias: true, nested: true)
	if ts.kind_of(param) != .array || ts.is_ref(param) {
		return false
	}
	arg_expr := c.ast.expr(arg)
	fa_elem :types.TypeId= 0
	fa_len := 0
	if arg_expr.kind == .array_init && arg_expr.data.array_ini.is_fixed {
		// A fixed array literal knows its own length. The CAT packs a variadic call's arguments this way
		literal_type := c.facts().resolve_type(arg_expr.data.array_ini.tid, scope, ptr: false, alias: true, nested: true)
		if ts.kind_of(literal_type) != .fixed_array || ts.is_ref(literal_type) {
			return false
		}
		fa_elem = ts.get(literal_type).data.fa.value_type
		fa_len = arg_expr.data.array_ini.exprs.len
	} else {
		arg_type := c.infer.infer_type_of_expr(c.ast, scope, arg_expr) or { return false }
		resolved_arg := c.facts().resolve_type(arg_type, scope, ptr: false, alias: true, nested: true)
		if ts.kind_of(resolved_arg) != .fixed_array || ts.is_ref(resolved_arg) {
			return false
		}
		fa_elem = ts.get(resolved_arg).data.fa.value_type
		fa_len = ts.get(resolved_arg).data.fa.len
	}
	if fa_len < 0 {
		return false
	}
	array_tid := c.type_id_of_ident(w.c_builtin_array_ident, w.c_global_ident) or { return false }
	elem_tid := c.rt_type_id(fa_elem, scope)
	if elem_tid == u16(bytecode.c_rt_none) {
		return false
	}
	stride := c.elem_stride(elem_tid)
	void_ptr_tid := c.rt_type_id(ts.with_refs(ts.tid_void(), 1), scope)

	ptr_offset := c.alloc_frame_data(u32(c.rt_types().get(void_ptr_tid).size), 8)
	c.emit_op_u32(.frame_addr, ptr_offset)
	c.expr(arg)
	c.emit_op_short(.store, void_ptr_tid)

	c.emit_aggregate_storage(array_tid)
	c.emit_op(.dup)
	data_tid := c.emit_field_addr(array_tid, w.c_array_data_field, w.Pos{})
	c.emit_op_u32(.frame_addr, ptr_offset)
	c.emit_op_short(.load, void_ptr_tid)
	c.emit_op_short(.store, data_tid)
	c.emit_view_int(array_tid, w.c_array_len_field, fa_len)
	c.emit_view_int(array_tid, w.c_array_cap_field, fa_len)
	c.emit_view_int(array_tid, w.c_array_elem_size_field, int(stride))
	c.emit_view_int(array_tid, w.c_array_elem_type_field, 0)

	c.emit_op_short(.load, array_tid)
	return true
}

// emit_view_int stores `value` in field `field` of the type whose address is on the stack.
fn (c &Compiler) emit_view_int(base_tid u16, field string, value int) {
	c.emit_op(.dup)
	field_tid := c.emit_field_addr(base_tid, field, w.Pos{})
	c.emit_constant(int(value))
	c.emit_op_short(.store, field_tid)
}

// call_return_type_id returns the runtime type of `expr`'s' evaluation.
fn (c &Compiler) call_return_type_id(expr ast.Expr) u16 {
	scope := if expr.data.call.scope_id != '' { expr.data.call.scope_id } else { c.ast.scope_id }
	tid :: c.expr_type_of(expr, scope)
	if tid != u16(bytecode.c_rt_none) {
		return tid
	}
	ts := c.types_reg()
	callee := c.ast.expr(expr.data.call.left)
	if callee.kind == .ident {
		fn_type := c.find_type(callee.data.ident.value, scope)
		if fn_type > 0 {
			if ts.kind_of(fn_type) == .fn_type {
				rt := ts.get(fn_type).data.fnt.return_type
				if rt != types.c_tid_nothing {
					return c.rt_type_id(rt, scope)
				}
			}
		}
		return u16(bytecode.c_rt_none)
	}
	if callee.kind == .member {
		if fn_type := c.infer.resolve_method_fn_type(c.ast, scope, callee) {
			rt := ts.get(fn_type).data.fnt.return_type
			if rt != types.c_tid_nothing {
				return c.rt_type_id(rt, scope)
			}
		}
		if fn_type := c.module_fn_type(callee) {
			rt := ts.get(fn_type).data.fnt.return_type
			if rt != types.c_tid_nothing {
				return c.rt_type_id(rt, scope)
			}
		}
	}
	return u16(bytecode.c_rt_none)
}

// frame_data_size returns the frame data size in bytes.
@[inline]
pub fn (c &Compiler) frame_data_size() u32 {
	return c.data_size
}

// frame_context_offset returns the offset of the compiled function's `context` copy.
@[inline]
pub fn (c &Compiler) frame_context_offset() u32 {
	return c.context_offset
}

// scan_addr_taken records every ident (`&<ident>`) taken an address of in the program.
fn (c &Compiler) scan_addr_taken() {
	if c.facts().addr_taken_known {
		for ident, _ in c.facts().addr_taken {
			c.addr_taken[ident] = true
		}
		return
	}
	if c.ast == nil {
		return
	}
	c.scan_addr_taken_in(c.ast)
	for _, m in c.facts().modules {
		c.scan_addr_taken_in(m.code_ast)
	}
}

fn (c &Compiler) scan_addr_taken_in(code_ast &ast.Ast) {
	for i := 0; i < code_ast.exprs.len; i++ {
		expr :: code_ast.exprs[i]
		if expr.kind == .prefix {
			if expr.data.prefix.operator.kind == .amp {
				right_id := expr.data.prefix.right
				for {
					right :: code_ast.expr(right_id)
					if right.kind == .member {
						right_id = right.data.ident.left
					} else if right.kind == .index {
						right_id = right.data.index.left
					} else {
						if right.kind == .ident {
							c.addr_taken[right.data.ident.value] = true
						}
						break
					}
				}
			}
		} else if expr.kind == .fn_expr {
			for capture in code_ast.fn_data(expr).captures {
				if capture.by_ref {
					c.addr_taken[capture.ident] = true
				}
			}
		}
	}
}

fn (c &Compiler) alloc_globals_data_for(type_id u16) u32 {
	rt :: c.rt_types().get(type_id)
	align := if rt.align > 0 { rt.align } else { u32(1) }
	memory := c.config.memory
	offset :: ((memory.globals_data_size + align - 1) / align) * align
	memory.globals_data_size = offset + if rt.size > 0 { rt.size } else { u32(1) }
	return offset
}

@[params]
struct StorageConfig {
	by_value bool
}

fn (c &Compiler) give_storage(symbol Symbol, type_id u16, config StorageConfig) Symbol {
	if type_id == u16(bytecode.c_rt_none) || symbol.in_data {
		return symbol
	}
	typed := symbol
	typed.type_id = type_id
	c.symbols[symbol.ident] = typed
	if !c.is_aggregate_type(type_id) && symbol.ident !in c.addr_taken {
		return typed
	}
	kind :: c.rt_types().get(type_id).kind
	if (kind == .array || kind == .map) && !config.by_value {
		// `array` and `map` values are always implicitly passed by reference on VM and C backends
		return typed
	}
	if symbol.scope != .local && symbol.scope != .global {
		return typed
	}
	updated := symbol
	updated.type_id = type_id
	updated.in_data = true
	updated.data_offset = if symbol.scope == .global {
		c.alloc_globals_data_for(type_id)
	} else {
		c.alloc_frame_data_for(type_id)
	}
	c.symbols[symbol.ident] = updated
	return updated
}

// var_type_id returns the runtime type id of variable `ident`.
fn (c &Compiler) var_type_id(ident string, scope_id string) u16 {
	found := c.facts().find_var(ident, scope_id)
	if found <= 0 {
		return u16(bytecode.c_rt_none)
	}
	return c.rt_type_id(found, scope_id)
}

// elem_stride returns the byte stride of an element of type `type_id`, alignment included.
@[inline]
fn (c &Compiler) elem_stride(type_id u16) u32 {
	rt :: c.rt_types().get(type_id)
	align := if rt.align > 0 { rt.align } else { u32(1) }
	return ((rt.size + align - 1) / align) * align
}

// index_elem_type returns the element type of `base_tid` and whether the index goes through the builtin `array` type.
fn (c &Compiler) index_elem_type(base_tid u16) ?IndexElemTypeRetRes {
	rt :: c.rt_types().get(base_tid)
	if rt.kind == .ptr {
		if rt.elem == u16(bytecode.c_rt_none) {
			// An untyped `&void` indexes bytes
			return IndexElemTypeRetRes{
				elem: u16(0)
			}
		}
		pointee :: c.rt_types().get(rt.elem)
		// `&[N]T` and `&[]T` index what they point *at*, not the pointer
		return match pointee.kind {
			.fixed_array { IndexElemTypeRetRes{elem: pointee.elem} }
			.array { IndexElemTypeRetRes{elem: pointee.elem, through_array: true} }
			else { IndexElemTypeRetRes{elem: rt.elem} }
		}
	}
	if rt.kind == .array {
		return IndexElemTypeRetRes{
			elem:          rt.elem
			through_array: true
		}
	}
	if rt.kind == .fixed_array {
		return IndexElemTypeRetRes{
			elem: rt.elem
		}
	}
	return none
}

// emit_member_field_access reads field `ident` from the type the left side of `expr` evaluates to
fn (c &Compiler) emit_member_field_access(expr ast.Expr, ident string) {
	c.expr(expr.data.ident.left)
	base_tid := c.base_type_id(expr.data.ident.left, expr.data.ident.scope_id)
	if !c.emit_field_read(base_tid, ident, expr.pos) {
		c.error('(${@code.file}:${@code.line}) "${c.rt_types().get(base_tid).ident}" has no field "${ident}" (left is a ${c.ast.expr(expr.data.ident.left).kind})'@error,
			pos: expr.pos
		)
	}
}

// base_type_id returns the runtime type of the value `expr_id` evaluates to
fn (c &Compiler) base_type_id(expr_id ast.ExprId, scope_id string) u16 {
	// the CAT typed all expressions
	cat_t := c.ast.expr_type(expr_id)
	if cat_t > 0 {
		return c.rt_type_id(cat_t, scope_id)
	}
	expr := c.ast.expr(expr_id)
	tid :: c.expr_type_of(expr, scope_id)
	if tid != u16(bytecode.c_rt_none) {
		return tid
	}
	if expr.kind == .struct_init {
		scope := if expr.data.struct_ini.origin_scope_id != '' { expr.data.struct_ini.origin_scope_id } else { scope_id }
		return c.type_id_of_ident(expr.data.struct_ini.value, scope) or { u16(bytecode.c_rt_none) }
	}
	if expr.kind == .ident {
		by_facts :: c.var_type_id(expr.data.ident.value, scope_id)
		if by_facts != u16(bytecode.c_rt_none) {
			return by_facts
		}
		if expr.data.ident.value in c.symbols {
			return c.symbols[expr.data.ident.value].type_id
		}
		return u16(bytecode.c_rt_none)
	}
	if expr.kind == .group {
		return c.base_type_id(expr.data.group.left, scope_id)
	}
	if expr.kind == .cast_expr {
		return c.rt_type_id(expr.data.group.tid, scope_id)
	}
	if expr.kind == .call {
		return c.call_return_type_id(expr)
	}
	if expr.kind == .prefix {
		if expr.data.prefix.operator.kind == .star {
			base := c.base_type_id(expr.data.prefix.right, scope_id)
			if base != u16(bytecode.c_rt_none) {
				rt :: c.rt_types().get(base)
				if rt.kind == .ptr {
					return rt.elem
				}
			}
		}
	}
	if expr.kind == .member {
		// chained access (`a.b.c`)
		base := c.base_type_id(expr.data.ident.left, if expr.data.ident.scope_id != '' {
			expr.data.ident.scope_id
		} else {
			scope_id
		})
		if base != u16(bytecode.c_rt_none) {
			rt_type :: c.rt_types().get(base)
			holder := if rt_type.kind == .ptr { c.rt_types().get(rt_type.elem) } else { rt_type }
			if field := holder.field(expr.data.ident.value) {
				return field.type_id
			}
		}
	}
	return u16(bytecode.c_rt_none)
}

// emit_context_field emits a read of field `ident` of the implicit `context`.
fn (c &Compiler) emit_context_field(ident string, pos w.Pos) {
	c.emit_op(.get_context)
	field_tid := c.emit_field_addr(c.context_type_id(), ident, pos)
	c.emit_op_short(.load, field_tid)
}

// emit_enum_value emits a constant of variant in `e`.
fn (c &Compiler) emit_enum_value(e types.TypeId, value i64) {
	en :: c.types_reg().get(e).data.en
	c.emit_enum_constant(en.ident, en.scope_id, value)
}

// emit_enum_constant emits a constant of enum variant.
fn (c &Compiler) emit_enum_constant(enum_ident string, scope_id string, value i64) {
	constant := bytecode.value_of(i64(value))
	if tid := c.type_id_of_ident(enum_ident, scope_id) {
		rt :: c.rt_types().get(tid)
		if rt.kind == .enum {
			constant = constant.cast_to(rt.prim)
			constant.type_id = tid
		}
	}
	c.emit_constant(constant)
}

// emit_addr_of_symbol pushes the address of `symbol`'s storage.
fn (c &Compiler) emit_addr_of_symbol(symbol Symbol, pos w.Pos) {
	if !symbol.in_data && symbol.type_id != u16(bytecode.c_rt_none) && c.is_aggregate_type(symbol.type_id) {
		c.load_symbol(symbol)
		return
	}
	if !symbol.in_data {
		c.error('(${@code.file}:${@code.line}) "${symbol.ident}" has no address. Its type could not be determined (frame layout pass gave no storage)'@error,
			pos: pos
		)
		return
	}
	match symbol.scope {
		.local {
			c.emit_op_u32(.frame_addr, symbol.data_offset)
		}
		.global {
			c.emit_op_u32(.global_addr, symbol.data_offset)
		}
		.free {
			// capture by-reference
			c.emit_op_byte(.get_free, u8(symbol.index))
		}
		else {
			c.error('address-of "&" not supported for ${symbol.scope} variables'@error, pos: pos)
		}
	}
}

// emit_load_pointee emits load op for reading value of where `expr_id` (`&T`) points to.
fn (c &Compiler) emit_load_pointee(expr_id ast.ExprId, scope_id string) {
	ptr_tid := c.base_type_id(expr_id, scope_id)
	pointee := u16(bytecode.c_rt_none)
	if ptr_tid != u16(bytecode.c_rt_none) {
		rt :: c.rt_types().get(ptr_tid)
		if rt.kind == .ptr {
			pointee = rt.elem
		}
	}
	if pointee == u16(bytecode.c_rt_none) {
		// untyped `&void`
		pointee = c.rt_type_id(c.types_reg().add_primitive(.u8), scope_id)
	}
	c.emit_op_short(.load, pointee)
}

fn (c &Compiler) alloc_frame_data(size u32, align u32) u32 {
	a := if align > 0 { align } else { u32(1) }
	offset :: ((c.data_size + a - 1) / a) * a
	c.data_size = offset + if size > 0 { size } else { u32(1) }
	return offset
}

@[inline]
fn (c &Compiler) alloc_frame_data_for(type_id u16) u32 {
	rt :: c.rt_types().get(type_id)
	return c.alloc_frame_data(rt.size, rt.align)
}

// rt_types returns the program's runtime type table.
@[inline]
fn (c &Compiler) rt_types() &bytecode.RtTypeTable {
	memory := c.config.memory
	return &memory.rt_types
}

// is_aggregate_type returns `true` if a value of `type_id` is always in memory.
@[inline]
fn (c &Compiler) is_aggregate_type(type_id u16) bool {
	return c.rt_types().get(type_id).kind.is_aggregate()
}

// expr_type_id returns the runtime type id of `expr`, or `c_rt_none` if it can not be inferred.
@[inline]
fn (c &Compiler) expr_type_id(id ast.ExprId, scope_id string) u16 {
	return c.expr_type_of(c.ast.expr(id), scope_id)
}

// `scope_id` is the scope the type is *used* in.
fn (c &Compiler) rt_type_id(t types.TypeId, scope_id string) u16 {
	resolved := resolve_type_ref(c.facts(), t, scope_id)
	memory := c.config.memory
	return memory.rt_types.register_type(resolved)
}

fn rt_resolve_type_ref(ctx &void, t types.TypeId, scope_id string) types.TypeId {
	return resolve_type_ref(&facts.Facts(ctx), t, scope_id)
}

// resolve_type_ref resolves `t` as seen from `scope_id`.
fn resolve_type_ref(f &facts.Facts, t types.TypeId, scope_id string) types.TypeId {
	if t <= 0 {
		return t
	}
	ts := f.types_reg
	key := if scope_id == '' { w.c_global_ident } else { scope_id }
	resolved := f.resolve_type(t, key, ptr: false, alias: true, nested: true)
	bare := ts.with_refs(resolved, 0)
	if ts.kind_of(bare) != .deferred {
		return resolved
	}
	deferred := ts.get(bare).data.type_name
	for scope in [deferred.scope_id, key, w.c_global_ident] {
		if scope == '' {
			continue
		}
		r := f.find_object(deferred.ident, scope)
		if r.found() {
			obj := f.object_at(r.si, r.oi)
			if obj.kind != .var_obj && obj.tid > 0 {
				return f.resolve_type(ts.with_refs(obj.tid, ts.refs(obj.tid) + ts.refs(resolved)), scope, ptr: false, alias: true, nested: true)
			}
		}
	}
	return resolved
}

fn (c &Compiler) fn_param_types(fn_tid types.TypeId) []types.TypeId {
	params :: c.types_reg().get(fn_tid).data.fnt.params
	out := []types.TypeId{cap: params.len, @allocator: c.config.allocator}
	for param in params {
		out << c.variadic_param_type(param)
	}
	return out
}

struct IndexElemTypeRetRes {
	elem          u16
	through_array bool
}

fn (c &Compiler) expr_type_of(expr ast.Expr, scope_id string) u16 {
	inferred := c.infer.infer_type_of_expr(c.ast, scope_id, expr) or { return u16(bytecode.c_rt_none) }
	return c.rt_type_id(inferred, scope_id)
}
