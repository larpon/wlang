$import w
$import w.bytecode as bc
$import w.target
$import w.types

// struct_type returns a struct type `ident` declared in `scope_id` with `fields`.
fn struct_type(ts &types.Types, ident string, scope_id string, fields []types.TypeField) types.TypeId {
	return ts.add(types.TypeRec{
		kind: .struct_type
		data: types.TypeData{
			st: types.StructData{ident: ident, scope_id: scope_id, fields: fields}
		}
	})
}

// point_type returns `struct Point { x u8 y i64 }` declared in `global`.
fn point_type(ts &types.Types) types.TypeId {
	fields := []types.TypeField{@allocator: ts.allocator}
	fields << types.TypeField{ident: 'x', tid: ts.add_primitive(.u8)}
	fields << types.TypeField{ident: 'y', tid: ts.add_primitive(.i64)}
	return struct_type(ts, 'Point', w.c_global_ident, fields)
}

// new_table returns a runtime type table over `ts` with the `host_64` layout.
fn new_table(ts &types.Types) bc.RtTypeTable {
	t := bc.make_rt_type_table(ts)
	t.layout = target.host_64()
	return t
}

fn test_primitive_and_ref_types() {
	ts := types.new_types()
	t := new_table(ts)
	defer {
		t.free()
		ts.free()
	}
	int_id := t.register_type(ts.add_primitive(.int))
	assert int_id != bc.c_rt_none
	int_rt := t.get(int_id)
	assert int_rt.kind == .prim
	assert int_rt.size == 4
	assert int_rt.prim == .int

	assert t.register_type(ts.add_primitive(.int)) == int_id

	ref_id := t.register_type(ts.with_refs(ts.add_primitive(.int), 1))
	assert ref_id != int_id
	ref_rt := t.get(ref_id)
	assert ref_rt.kind == .ptr
	assert ref_rt.size == u32(target.host_64().pointer_size)
	assert ref_rt.elem == int_id
}

fn test_struct_fields_carry_c_abi_offsets() {
	ts := types.new_types()
	t := new_table(ts)
	defer {
		t.free()
		ts.free()
	}
	id := t.register_type(point_type(ts))
	rt := t.get(id)
	assert rt.kind == .struct
	assert rt.ident == 'Point'
	// `u8` then `i64`: 1 byte, 7 padding, 8 bytes
	assert rt.size == 16
	assert rt.align == 8
	x := rt.field('x') or { panic('no field x') }
	y := rt.field('y') or { panic('no field y') }
	assert x.offset == 0
	assert y.offset == 8
	assert t.get(y.type_id).size == 8
}

fn test_struct_identity_is_per_declaring_scope() {
	ts := types.new_types()
	t := new_table(ts)
	defer {
		t.free()
		ts.free()
	}
	local := t.register_type(point_type(ts))
	other_fields := []types.TypeField{@allocator: ts.allocator}
	other_fields << types.TypeField{ident: 'x', tid: ts.add_primitive(.u8)}
	other_fields << types.TypeField{ident: 'y', tid: ts.add_primitive(.i64)}
	other := t.register_type(struct_type(ts, 'Point', '${w.c_global_ident}.othermod'@temp, other_fields))
	assert local != other, 'a same named type from another module must be its own runtime type'
}

fn test_string_type_is_native() {
	ts := types.new_types()
	t := new_table(ts)
	defer {
		t.free()
		ts.free()
	}
	rt := t.get(t.register_type(ts.tid_string()))
	assert rt.kind == .string
	layout := target.host_64()
	assert rt.size == u32(layout.size_of(ts, ts.tid_string()))
	str_field := rt.field(w.c_string_str_field) or { panic('no str field') }
	len_field := rt.field(w.c_string_len_field) or { panic('no len field') }
	assert str_field.offset == 0
	assert len_field.offset == 8
}

fn test_fixed_array_stride() {
	ts := types.new_types()
	t := new_table(ts)
	defer {
		t.free()
		ts.free()
	}
	rt := t.get(t.register_type(ts.add_fixed_array(point_type(ts), 4, 0)))
	assert rt.kind == .fixed_array
	assert rt.len == 4
	assert rt.size == 4 * 16
	assert t.get(rt.elem).ident == 'Point'
}

fn test_enum_uses_its_backing_kind() {
	ts := types.new_types()
	t := new_table(ts)
	defer {
		t.free()
		ts.free()
	}
	color := ts.add(types.TypeRec{
		kind: .enum_type
		data: types.TypeData{
			en: types.EnumData{ident: 'Color', scope_id: w.c_global_ident, as_prim: .u16}
		}
	})
	rt := t.get(t.register_type(color))
	assert rt.kind == .enum
	assert rt.size == 2
	assert rt.prim == .u16
}

fn test_self_referencing_struct_terminates() {
	// Tests self referenceing `struct Node { next &Node }`
	ts := types.new_types()
	t := new_table(ts)
	defer {
		t.free()
		ts.free()
	}
	fields := []types.TypeField{@allocator: ts.allocator}
	fields << types.TypeField{ident: 'next', tid: ts.add_deferred(w.c_global_ident, 'Node', 1)}
	rt := t.get(t.register_type(struct_type(ts, 'Node', w.c_global_ident, fields)))
	assert rt.kind == .struct
	assert rt.size == u32(target.host_64().pointer_size)
	next := rt.field('next') or { panic('no field next') }
	next_rt := t.get(next.type_id)
	assert next_rt.kind == .ptr
	assert next_rt.elem == bc.c_rt_none
}

fn test_array_value_is_the_builtin_type() {
	ts := types.new_types()
	t := new_table(ts)
	defer {
		t.free()
		ts.free()
	}
	fields := []types.TypeField{@allocator: ts.allocator}
	fields << types.TypeField{ident: 'data', tid: ts.with_refs(ts.tid_void(), 1)}
	fields << types.TypeField{ident: 'len', tid: ts.add_primitive(.int)}
	fields << types.TypeField{ident: 'cap', tid: ts.add_primitive(.int)}
	array_type := struct_type(ts, w.c_builtin_array_ident, w.c_global_ident, fields)
	t.set_builtin_types(array_type, array_type)
	rt := t.get(t.register_type(ts.add_array(point_type(ts))))
	assert rt.kind == .array
	assert rt.size == u32(t.layout.array_size), 'a `[]T` value is the builtin `array` type'
	assert t.get(rt.elem).ident == 'Point'
	data := rt.field('data') or { panic('no data field') }
	assert data.offset == 0
}
