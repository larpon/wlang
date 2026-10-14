// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module vm

import w
import w.ast
import w.facts { Facts, ScopeKey }
import w.types
import w.bytecode as bc

// type_id_of_ident returns the runtime type id of the type declared as `ident` in `scope_id`.
fn (mut c Compiler) type_id_of_ident(ident string, scope_id string) ?u16 {
	if ident == '' {
		return none
	}
	key := if scope_id == '' { w.c_global_ident } else { scope_id }
	type_opt, _ := c.facts().find_type(ident, ScopeKey.from_id(key))
	if found := type_opt {
		return c.rt_type_id(found, key)
	}
	return none
}

// emit_unwrap_to_type unwraps `&`s until the type itself is encountered, emitting a `load` for every extra level of indirection.
// emit_unwrap_to_type returns the type's type id. The address of the type should be left on the stack.
fn (mut c Compiler) emit_unwrap_to_type(base_tid u16) u16 {
	mut tid := base_tid
	for {
		rt := c.rt_types().get(tid)
		if rt.kind != .ptr {
			return tid
		}
		inner := c.rt_types().get(rt.elem)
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
fn (mut c Compiler) emit_move_slot_to_storage(symbol Symbol, pos w.Pos) {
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
fn (mut c Compiler) emit_field_read(base_tid u16, ident string, pos w.Pos) bool {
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
	field := rt.field(ident) or { return false }
	if field.offset != 0 {
		c.emit_op_u32(.field, field.offset)
	}
	c.emit_op_short(.load, field.type_id)
	return true
}

// emit_field_addr emit operation to turn address on the stack into an address field `ident`.
// emit_field_addr returns the field's runtime type id.
fn (mut c Compiler) emit_field_addr(base_tid u16, ident string, pos w.Pos) u16 {
	unwrapped_tid := c.emit_unwrap_to_type(base_tid)
	rt := c.rt_types().get(unwrapped_tid)
	field := rt.field(ident) or {
		c.error('(${@FILE_LINE}) "${rt.ident}" has no field "${ident}"', pos: pos)
		return bc.c_rt_none
	}
	if field.offset != 0 {
		c.emit_op_u32(.field, field.offset)
	}
	return field.type_id
}

// emit_aggregate_storage reserves per site frame storage for an aggregate of `type_id`.
fn (mut c Compiler) emit_aggregate_storage(type_id u16) u32 {
	offset := c.alloc_frame_data_for(type_id)
	size := c.rt_types().get(type_id).size
	c.emit_op_u32(.zero, offset)
	c.emit_u32(size)
	c.emit_op_u32(.frame_addr, offset)
	return offset
}

// context_type_id returns the runtime type id of the builtin `context` type.
fn (mut c Compiler) context_type_id() u16 {
	return c.type_id_of_ident(w.c_builtin_context_ident, w.c_global_ident) or { bc.c_rt_none }
}

// emit_call emits a call.
fn (mut c Compiler) emit_call(expr ast.CallExpr, arg_count int) {
	mut size := u32(0)
	mut align := u32(1)
	ret_tid := c.call_return_type_id(expr)
	if ret_tid != bc.c_rt_none && c.is_aggregate_type(ret_tid) {
		rt := c.rt_types().get(ret_tid)
		size = rt.size
		align = rt.align
	}
	if expr.propagate || expr.or_block != ast.c_nothing {
		// A call can fail and an `IError` returned, so there has to be room ...
		if err_tid := c.type_id_of_ident(w.c_builtin_ierror_ident, w.c_global_ident) {
			err_rt := c.rt_types().get(err_tid)
			if err_rt.size > size {
				size = err_rt.size
			}
			if err_rt.align > align {
				align = err_rt.align
			}
		}
	}
	mut dest_offset := u32(0)
	if size > 0 {
		dest_offset = c.alloc_frame_data(size, align)
	}
	c.emit_op_byte(.call, u8(arg_count))
	c.emit_u32(dest_offset)
}

// variadic_param_type returns the type of the variadic parameter `ident ...T`.
// NOTE: CAT rewrites these as fixed arrays (see also `cgen`'s fixed array "view").
fn variadic_param_type(param types.Parameter) types.Type {
	if !param.is_variadic {
		return param.type
	}
	base := param.type.unwrap_alias()
	if base is types.FixedArray {
		return types.Type(types.Array{
			value_type: base.value_type
		})
	}
	return param.type
}

// call_param_types returns the parameter types of `expr`'s callee, or an empty list.
fn (mut c Compiler) call_param_types(expr ast.CallExpr) []types.Type {
	scope := if expr.scope_id != '' { expr.scope_id } else { c.ast.scope_id }
	key := ScopeKey.from_id(scope)
	callee := c.ast.expr(expr.callee)
	if callee is ast.IdentExpr {
		fn_type_opt, _ := c.facts().find_type(callee.value, key)
		if fn_type := fn_type_opt {
			if fn_type is types.FnType {
				return fn_type.params.map(variadic_param_type(it))
			}
		}
		return []types.Type{}
	}
	if callee is ast.MemberExpr {
		if fn_type := c.infer.resolve_method_fn_type(c.ast, scope, callee) {
			return fn_type.params.map(variadic_param_type(it))
		}
		if fn_type := c.module_fn_type(callee) {
			return fn_type.params.map(variadic_param_type(it))
		}
	}
	return []types.Type{}
}

// module_fn_type returns the type of the function a `<module>.<fn>`.
fn (mut c Compiler) module_fn_type(callee ast.MemberExpr) ?types.FnType {
	left := c.ast.expr(callee.left)
	if left !is ast.IdentExpr {
		return none
	}
	module_ast := c.facts().modules[(left as ast.IdentExpr).value] or { return none }
	key := ScopeKey.from_id(module_ast.scope_id)
	type_opt, _ := c.facts().find_type(callee.ident, key)
	found := type_opt or { return none }
	resolved := c.facts().resolve_type(found, key, nested: true, alias: true, ptr: false)
	if resolved is types.FnType {
		return resolved
	}
	return none
}

// emit_args emits `expr`'s call arguments.
fn (mut c Compiler) emit_args(expr ast.CallExpr) {
	params := c.call_param_types(expr)
	scope := if expr.scope_id != '' { expr.scope_id } else { c.ast.scope_id }
	for i, arg_expr in expr.args {
		if i < params.len && c.emit_array_view_arg(arg_expr, params[i], scope) {
			continue
		}
		c.expr(arg_expr)
	}
}

// emit_array_view_arg emits `arg` as an `array` type (over fixed array's elements)
// emit_array_view_arg returns `true` if it did the array switch-a-roo.
fn (mut c Compiler) emit_array_view_arg(arg ast.ExprId, param_type types.Type, scope string) bool {
	key := ScopeKey.from_id(scope)
	param := c.facts().resolve_type(param_type, key, nested: true, alias: true, ptr: false)
	if param !is types.Array {
		return false
	}
	arg_expr := c.ast.expr(arg)
	mut fa := types.FixedArray{}
	if arg_expr is ast.ArrayInitExpr && arg_expr.is_fixed {
		// A fixed array literal knows its own length. The CAT packs a variadic call's arguments this way
		literal_type := c.facts().resolve_type(arg_expr.type, key,
			nested: true
			alias:  true
			ptr:    false
		)
		if literal_type !is types.FixedArray {
			return false
		}
		fa = literal_type as types.FixedArray
		fa.len = arg_expr.exprs.len
	} else {
		arg_type := c.infer.infer_type_from_expr(c.ast, key, arg_expr) or { return false }
		resolved_arg := c.facts().resolve_type(arg_type, key,
			nested: true
			alias:  true
			ptr:    false
		)
		if resolved_arg !is types.FixedArray {
			return false
		}
		fa = resolved_arg as types.FixedArray
	}
	if fa.len < 0 {
		return false
	}
	array_tid := c.type_id_of_ident(w.c_builtin_array_ident, w.c_global_ident) or { return false }
	elem_tid := c.rt_type_id(fa.value_type, scope)
	if elem_tid == bc.c_rt_none {
		return false
	}
	stride := c.elem_stride(elem_tid)
	void_ptr_tid := c.rt_type_id(types.Type(types.Void{}).ref(), scope)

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
	c.emit_view_int(array_tid, w.c_array_len_field, fa.len)
	c.emit_view_int(array_tid, w.c_array_cap_field, fa.len)
	c.emit_view_int(array_tid, w.c_array_elem_size_field, int(stride))
	c.emit_view_int(array_tid, w.c_array_elem_type_field, 0)

	c.emit_op_short(.load, array_tid)
	return true
}

// emit_view_int stores `value` in field `field` of the type whose address is on the stack.
fn (mut c Compiler) emit_view_int(base_tid u16, field string, value int) {
	c.emit_op(.dup)
	field_tid := c.emit_field_addr(base_tid, field, w.Pos{})
	c.emit_constant(value)
	c.emit_op_short(.store, field_tid)
}

// call_return_type_id returns the runtime type of `expr`'s' evaluation.
fn (mut c Compiler) call_return_type_id(expr ast.CallExpr) u16 {
	scope := if expr.scope_id != '' { expr.scope_id } else { c.ast.scope_id }
	tid := c.expr_type_id(ast.Expr(expr), scope)
	if tid != bc.c_rt_none {
		return tid
	}
	callee := c.ast.expr(expr.callee)
	key := ScopeKey.from_id(scope)
	if callee is ast.IdentExpr {
		fn_type_opt, _ := c.facts().find_type(callee.value, key)
		if fn_type := fn_type_opt {
			if fn_type is types.FnType {
				if rt := fn_type.return_type.get() {
					return c.rt_type_id(rt, scope)
				}
			}
		}
		return bc.c_rt_none
	}
	if callee is ast.MemberExpr {
		if fn_type := c.infer.resolve_method_fn_type(c.ast, scope, callee) {
			if rt := fn_type.return_type.get() {
				return c.rt_type_id(rt, scope)
			}
		}
		if fn_type := c.module_fn_type(callee) {
			if rt := fn_type.return_type.get() {
				return c.rt_type_id(rt, scope)
			}
		}
	}
	return bc.c_rt_none
}

// frame_data_size returns the frame data size in bytes.
pub fn (c &Compiler) frame_data_size() u32 {
	return c.data_size
}

// frame_context_offset returns the offset of the compiled function's `context` copy.
pub fn (c &Compiler) frame_context_offset() u32 {
	return c.context_offset
}

// scan_addr_taken records every ident (`&<ident>`) taken an address of in the program.
fn (mut c Compiler) scan_addr_taken() {
	if c.ast == unsafe { nil } {
		return
	}
	c.scan_addr_taken_in(c.ast)
	for _, module_ast in c.facts().modules {
		c.scan_addr_taken_in(&module_ast)
	}
}

fn (mut c Compiler) scan_addr_taken_in(code_ast &ast.AST) {
	for expr in code_ast.exprs {
		if expr is ast.PrefixExpr {
			if expr.operator.kind == .amp {
				mut right_id := expr.right
				for {
					right := code_ast.expr(right_id)
					if right is ast.MemberExpr {
						right_id = right.left
					} else if right is ast.IndexExpr {
						right_id = right.left
					} else {
						if right is ast.IdentExpr {
							c.addr_taken[right.value] = true
						}
						break
					}
				}
			}
		}
	}
}

fn (mut c Compiler) alloc_globals_data_for(type_id u16) u32 {
	rt := c.rt_types().get(type_id)
	align := if rt.align > 0 { rt.align } else { u32(1) }
	mut memory := c.config.memory
	offset := ((memory.globals_data_size + align - 1) / align) * align
	memory.globals_data_size = offset + if rt.size > 0 { rt.size } else { u32(1) }
	return offset
}

@[params]
struct StorageConfig {
	by_value bool
}

fn (mut c Compiler) give_storage(symbol Symbol, type_id u16, config StorageConfig) Symbol {
	if type_id == bc.c_rt_none || symbol.in_data {
		return symbol
	}
	mut typed := symbol
	typed.type_id = type_id
	c.symbols[symbol.ident] = typed
	if !c.is_aggregate_type(type_id) && symbol.ident !in c.addr_taken {
		return typed
	}
	kind := c.rt_types().get(type_id).kind
	if (kind == .array || kind == .map) && !config.by_value {
		// `array` and `map` values are always implicitly passed by reference on VM and C backends
		return typed
	}
	if symbol.scope !in [Scope.local, .global] {
		return typed
	}
	mut updated := symbol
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
fn (mut c Compiler) var_type_id(ident string, scope_id string) u16 {
	key := ScopeKey.from_id(scope_id)
	var_opt, _ := c.facts().find_var(ident, key)
	found := var_opt or { return bc.c_rt_none }
	return c.rt_type_id(found.type, scope_id)
}

// elem_stride returns the byte stride of an element of type `type_id`, alignment included.
fn (mut c Compiler) elem_stride(type_id u16) u32 {
	rt := c.rt_types().get(type_id)
	align := if rt.align > 0 { rt.align } else { u32(1) }
	return ((rt.size + align - 1) / align) * align
}

// index_elem_type returns the element type of `base_tid` and whether the index goes through the builtin `array` type.
fn (mut c Compiler) index_elem_type(base_tid u16) ?(u16, bool) {
	rt := c.rt_types().get(base_tid)
	if rt.kind == .ptr {
		if rt.elem == bc.c_rt_none {
			// An untyped `&void` indexes bytes
			return u16(0), false
		}
		pointee := c.rt_types().get(rt.elem)
		return match pointee.kind {
			// `&[N]T` and `&[]T` index what they point *at*, not the pointer
			.fixed_array { pointee.elem, false }
			.array { pointee.elem, true }
			else { rt.elem, false }
		}
	}
	return match rt.kind {
		.array { rt.elem, true }
		.fixed_array { rt.elem, false }
		else { none }
	}
}

// emit_member_field_access reads field `ident` from the type the left side of `expr` evaluates to
fn (mut c Compiler) emit_member_field_access(expr ast.MemberExpr, ident string) {
	c.expr(expr.left)
	base_tid := c.base_type_id(expr.left, expr.scope_id)
	if !c.emit_field_read(base_tid, ident, expr.pos) {
		c.error('(${@FILE_LINE}) "${c.rt_types().get(base_tid).ident}" has no field "${ident}" (left is a ${c.ast.expr(expr.left).type_name()})',
			pos: expr.pos
		)
	}
}

// base_type_id returns the runtime type of the value `expr_id` evaluates to
fn (mut c Compiler) base_type_id(expr_id ast.ExprId, scope_id string) u16 {
	expr := c.ast.expr(expr_id)
	tid := c.expr_type_id(expr, scope_id)
	if tid != bc.c_rt_none {
		return tid
	}
	if expr is ast.UnionOrStructInitExpr {
		scope := if expr.origin_scope_id != '' { expr.origin_scope_id } else { scope_id }
		return c.type_id_of_ident(expr.type_ident, scope) or { bc.c_rt_none }
	}
	if expr is ast.IdentExpr {
		by_facts := c.var_type_id(expr.value, scope_id)
		if by_facts != bc.c_rt_none {
			return by_facts
		}
		if symbol := c.symbols[expr.value] {
			return symbol.type_id
		}
		return bc.c_rt_none
	}
	if expr is ast.GroupExpr {
		return c.base_type_id(expr.expr, scope_id)
	}
	if expr is ast.CastExpr {
		return c.rt_type_id(expr.type, scope_id)
	}
	if expr is ast.CallExpr {
		return c.call_return_type_id(expr)
	}
	if expr is ast.PrefixExpr {
		if expr.operator.kind == .star {
			base := c.base_type_id(expr.right, scope_id)
			if base != bc.c_rt_none {
				rt := c.rt_types().get(base)
				if rt.kind == .ptr {
					return rt.elem
				}
			}
		}
	}
	if expr is ast.MemberExpr {
		// chained access (`a.b.c`)
		base := c.base_type_id(expr.left, if expr.scope_id != '' {
			expr.scope_id
		} else {
			scope_id
		})
		if base != bc.c_rt_none {
			rt_type := c.rt_types().get(base)
			holder := if rt_type.kind == .ptr { c.rt_types().get(rt_type.elem) } else { rt_type }
			if field := holder.field(expr.ident) {
				return field.type_id
			}
		}
	}
	return bc.c_rt_none
}

// emit_context_field emits a read of field `ident` of the implicit `context`.
fn (mut c Compiler) emit_context_field(ident string, pos w.Pos) {
	c.emit_op(.get_context)
	field_tid := c.emit_field_addr(c.context_type_id(), ident, pos)
	c.emit_op_short(.load, field_tid)
}

// emit_enum_value emits a constant of variant in `e`.
fn (mut c Compiler) emit_enum_value(e types.Enum, value i64) {
	c.emit_enum_constant(e.ident, e.scope_id, value)
}

// emit_enum_constant emits a constant of enum variant.
fn (mut c Compiler) emit_enum_constant(enum_ident string, scope_id string, value i64) {
	mut constant := bc.value_of(value)
	if tid := c.type_id_of_ident(enum_ident, scope_id) {
		rt := c.rt_types().get(tid)
		if rt.kind == .enum {
			constant = constant.cast_to(rt.prim)
			constant.type_id = tid
		}
	}
	c.emit_constant(constant)
}

// emit_addr_of_symbol pushes the address of `symbol`'s storage.
fn (mut c Compiler) emit_addr_of_symbol(symbol Symbol, pos w.Pos) {
	if !symbol.in_data && symbol.type_id != bc.c_rt_none && c.is_aggregate_type(symbol.type_id) {
		c.load_symbol(symbol)
		return
	}
	if !symbol.in_data {
		c.error('(${@FILE_LINE}) "${symbol.ident}" has no address. Its type could not be determined (frame layout pass gave no storage)',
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
		else {
			c.error('address-of "&" not supported for ${symbol.scope} variables', pos: pos)
		}
	}
}

// emit_load_pointee emits a load op for reading the value `expr` (a `&T`) points at.
fn (mut c Compiler) emit_load_pointee(expr ast.Expr, scope_id string) {
	ptr_tid := c.expr_type_id(expr, scope_id)
	mut pointee := bc.c_rt_none
	if ptr_tid != bc.c_rt_none {
		rt := c.rt_types().get(ptr_tid)
		if rt.kind == .ptr {
			pointee = rt.elem
		}
	}
	if pointee == bc.c_rt_none {
		// untyped `&void`
		pointee = c.rt_type_id(types.Type(types.Primitive{ type: .u8 }), scope_id)
	}
	c.emit_op_short(.load, pointee)
}

fn (mut c Compiler) alloc_frame_data(size u32, align u32) u32 {
	a := if align > 0 { align } else { u32(1) }
	offset := ((c.data_size + a - 1) / a) * a
	c.data_size = offset + if size > 0 { size } else { u32(1) }
	return offset
}

fn (mut c Compiler) alloc_frame_data_for(type_id u16) u32 {
	rt := c.rt_types().get(type_id)
	return c.alloc_frame_data(rt.size, rt.align)
}

// rt_types returns the program's runtime type table.
@[inline]
fn (mut c Compiler) rt_types() &bc.RtTypeTable {
	mut memory := c.config.memory
	return &memory.rt_types
}

// is_aggregate_type returns `true` if a value of `type_id` is always in memory.
@[inline]
fn (mut c Compiler) is_aggregate_type(type_id u16) bool {
	return c.rt_types().get(type_id).kind.is_aggregate()
}

// expr_type_id returns the runtime type id of `expr`, or `c_rt_none` if it can not be inferred.
fn (mut c Compiler) expr_type_id(expr ast.Expr, scope_id string) u16 {
	key := ScopeKey.from_id(scope_id)
	inferred := c.infer.infer_type_from_expr(c.ast, key, expr) or { return bc.c_rt_none }
	return c.rt_type_id(inferred, scope_id)
}

// `scope_id` is the scope the type is *used* in.
fn (mut c Compiler) rt_type_id(t types.Type, scope_id string) u16 {
	resolved := resolve_type_ref(c.facts(), t, scope_id)
	mut memory := c.config.memory
	return memory.rt_types.register_type(resolved)
}

fn rt_resolve_type_ref(ctx voidptr, t types.Type, scope_id string) types.Type {
	return resolve_type_ref(unsafe { &Facts(ctx) }, t, scope_id)
}

// resolve_type_ref resolves `t` as seen from `scope_id`.
fn resolve_type_ref(f &Facts, t types.Type, scope_id string) types.Type {
	key := if scope_id == '' { w.c_global_ident } else { scope_id }
	resolved := f.resolve_type(t, ScopeKey.from_id(key), nested: true, alias: true, ptr: false)
	bare := resolved.with_refs(0)
	if bare !is types.Deferred {
		return resolved
	}
	deferred := bare as types.Deferred
	for scope in [deferred.scope_id, key, w.c_global_ident] {
		if scope == '' {
			continue
		}
		scope_key := ScopeKey.from_id(scope)
		type_opt, _ := f.find_type(deferred.ident, scope_key)
		if found := type_opt {
			return f.resolve_type(found.with_refs(found.refs() + resolved.refs()), scope_key,
				nested: true
				alias:  true
				ptr:    false
			)
		}
	}
	return resolved
}
