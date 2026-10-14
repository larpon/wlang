$import mem
$import w.target
$import w.types

fn main() {
	arena := mem.make_arena(cap: 262144)
	al := arena.allocator()
	ts := types.new_types(al)
	dl := target.host_64()

	// primitives
	tid_u8 := ts.add_primitive(.u8)
	tid_int := ts.add_primitive(.int)
	tid_i64 := ts.add_primitive(.i64)
	tid_f32 := ts.add_primitive(.f32)
	assert dl.size_of(ts, tid_u8) == 1
	assert dl.size_of(ts, tid_int) == 4
	assert dl.size_of(ts, tid_i64) == 8
	assert dl.align_of(ts, tid_f32) == 4

	tid_u8_ref := ts.add(types.TypeRec{
		kind: .primitive
		refs: 1
		data: types.TypeData{
			prim: types.PrimData{prim: .u8}
		}
	})
	assert dl.size_of(ts, tid_u8_ref) == 8
	assert dl.align_of(ts, tid_u8_ref) == 8

	assert dl.size_of(ts, ts.tid_string()) == 16
	assert dl.align_of(ts, ts.tid_string()) == 8

	assert dl.size_of(ts, ts.tid_rune()) == 4

	fields := []types.TypeField{cap: 3, @allocator: al}
	fields << types.TypeField{ident: 'a', tid: tid_u8}
	fields << types.TypeField{ident: 'b', tid: tid_i64}
	fields << types.TypeField{ident: 'c', tid: tid_u8}
	tid_s := ts.add(types.TypeRec{
		kind: .struct_type
		data: types.TypeData{
			st: types.StructData{ident: 'S', scope_id: 'global', fields: fields}
		}
	})
	assert dl.size_of(ts, tid_s) == 24
	assert dl.align_of(ts, tid_s) == 8
	offsets := dl.field_offsets(ts, fields, al)
	assert offsets[0] == 0
	assert offsets[1] == 8
	assert offsets[2] == 16

	ufields := []types.TypeField{cap: 2, @allocator: al}
	ufields << types.TypeField{ident: 'i', tid: tid_i64}
	ufields << types.TypeField{ident: 'b', tid: tid_u8}
	tid_u := ts.add(types.TypeRec{
		kind: .union_type
		data: types.TypeData{
			st: types.StructData{ident: 'U', scope_id: 'global', fields: ufields}
		}
	})
	assert dl.size_of(ts, tid_u) == 8
	assert dl.align_of(ts, tid_u) == 8

	tid_fa := ts.add_fixed_array(tid_int, 3, 0)
	assert dl.size_of(ts, tid_fa) == 12
	assert dl.align_of(ts, tid_fa) == 4

	evariants := []types.EnumField{cap: 1, @allocator: al}
	evariants << types.EnumField{ident: 'a', value: 0}
	tid_e := ts.add(types.TypeRec{
		kind: .enum_type
		data: types.TypeData{
			en: types.EnumData{ident: 'E', scope_id: 'global', enum_fields: evariants}
		}
	})
	assert dl.size_of(ts, tid_e) == 4

	afields := []types.TypeField{cap: 4, @allocator: al}
	afields << types.TypeField{ident: 'data', tid: tid_u8_ref}
	afields << types.TypeField{ident: 'len', tid: tid_int}
	afields << types.TypeField{ident: 'cap', tid: tid_int}
	afields << types.TypeField{ident: 'elem_size', tid: tid_int}
	tid_arr_struct := ts.add(types.TypeRec{
		kind: .struct_type
		data: types.TypeData{
			st: types.StructData{ident: 'array', scope_id: 'global', fields: afields}
		}
	})
	dl.set_builtin_types(ts, tid_arr_struct, tid_arr_struct)
	assert dl.array_size == 24
	assert dl.array_align == 8
	tid_arr := ts.add_array(tid_int)
	assert dl.size_of(ts, tid_arr) == 24

	dl.foreign['global.CFoo'] = target.CLayout{size: 56, align: 16}
	ffields := []types.TypeField{cap: 1, @allocator: al}
	ffields << types.TypeField{ident: 'x', tid: tid_int}
	tid_cf := ts.add(types.TypeRec{
		kind: .struct_type
		data: types.TypeData{
			st: types.StructData{ident: 'CFoo', scope_id: 'global', fields: ffields}
		}
	})
	assert dl.size_of(ts, tid_cf) == 56
	assert dl.align_of(ts, tid_cf) == 16

	println('target OK')
	arena.free()
}
