import w
import w.bytecode as bc
import w.target
import w.types

fn point_type() types.Type {
	return types.Type(types.Struct{
		ident:    'Point'
		scope_id: w.c_global_ident
		fields:   [
			types.Field{
				ident: 'x'
				type:  types.Type(types.primitive(.u8))
			},
			types.Field{
				ident: 'y'
				type:  types.Type(types.primitive(.i64))
			},
		]
	})
}

fn test_primitive_and_ref_types() {
	mut t := bc.RtTypeTable{}
	int_id := t.register_type(types.Type(types.primitive(.int)))
	assert int_id != bc.c_rt_none
	int_rt := t.get(int_id)
	assert int_rt.kind == .prim
	assert int_rt.size == 4
	assert int_rt.prim == .int

	assert t.register_type(types.Type(types.primitive(.int))) == int_id

	ref_id := t.register_type(types.Type(types.primitive(.int)).ref())
	assert ref_id != int_id
	ref_rt := t.get(ref_id)
	assert ref_rt.kind == .ptr
	assert ref_rt.size == u32(target.host_64.pointer_size)
	assert ref_rt.elem == int_id
}

fn test_struct_fields_carry_c_abi_offsets() {
	mut t := bc.RtTypeTable{}
	id := t.register_type(point_type())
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
	mut t := bc.RtTypeTable{}
	local := t.register_type(point_type())
	other := t.register_type(types.Type(types.Struct{
		ident:    'Point'
		scope_id: '${w.c_global_ident}.othermod'
		fields:   [
			types.Field{
				ident: 'x'
				type:  types.Type(types.primitive(.u8))
			},
			types.Field{
				ident: 'y'
				type:  types.Type(types.primitive(.i64))
			},
		]
	}))
	assert local != other, 'a same named type from another module must be its own runtime type'
}

fn test_string_type_is_native() {
	mut t := bc.RtTypeTable{}
	rt := t.get(t.register_type(types.Type(types.String{})))
	assert rt.kind == .string
	assert rt.size == u32(target.host_64.size_of(types.Type(types.String{})))
	str_field := rt.field(w.c_string_str_field) or { panic('no str field') }
	len_field := rt.field(w.c_string_len_field) or { panic('no len field') }
	assert str_field.offset == 0
	assert len_field.offset == 8
}

fn test_fixed_array_stride() {
	mut t := bc.RtTypeTable{}
	rt := t.get(t.register_type(types.Type(types.FixedArray{
		value_type: point_type()
		len:        4
	})))
	assert rt.kind == .fixed_array
	assert rt.len == 4
	assert rt.size == 4 * 16
	assert t.get(rt.elem).ident == 'Point'
}

fn test_enum_uses_its_backing_kind() {
	mut t := bc.RtTypeTable{}
	rt := t.get(t.register_type(types.Type(types.Enum{
		ident:    'Color'
		scope_id: w.c_global_ident
		as_type:  .u16
	})))
	assert rt.kind == .enum
	assert rt.size == 2
	assert rt.prim == .u16
}

fn test_self_referencing_struct_terminates() {
	// Tests self referenceing `struct Node { next &Node }`
	mut t := bc.RtTypeTable{}
	node := types.Struct{
		ident:    'Node'
		scope_id: w.c_global_ident
		fields:   [
			types.Field{
				ident: 'next'
				type:  types.Type(types.Deferred{
					ident:    'Node'
					scope_id: w.c_global_ident
					refs:     1
				})
			},
		]
	}
	rt := t.get(t.register_type(types.Type(node)))
	assert rt.kind == .struct
	assert rt.size == u32(target.host_64.pointer_size)
	next := rt.field('next') or { panic('no field next') }
	next_rt := t.get(next.type_id)
	assert next_rt.kind == .ptr
	assert next_rt.elem == bc.c_rt_none
}

fn test_array_value_is_the_builtin_type() {
	array_type := types.Type(types.Struct{
		ident:    w.c_builtin_array_ident
		scope_id: w.c_global_ident
		fields:   [
			types.Field{
				ident: 'data'
				type:  types.Type(types.Void{}).ref()
			},
			types.Field{
				ident: 'len'
				type:  types.Type(types.primitive(.int))
			},
			types.Field{
				ident: 'cap'
				type:  types.Type(types.primitive(.int))
			},
		]
	})
	mut layout := target.host_64
	layout.set_builtin_types(array_type, array_type)
	mut t := bc.RtTypeTable{
		layout:        layout
		builtin_array: array_type
		builtin_map:   array_type
	}
	rt := t.get(t.register_type(types.Type(types.Array{
		value_type: point_type()
	})))
	assert rt.kind == .array
	assert rt.size == u32(layout.array_size), 'a `[]T` value is the builtin `array` type'
	assert t.get(rt.elem).ident == 'Point'
	data := rt.field('data') or { panic('no data field') }
	assert data.offset == 0
}
