$import mem
$import w.types

fn main() {
	arena := mem.make_arena(cap: 262144)
	al := arena.allocator()
	ts := types.new_types(al)

	assert ts.ident(ts.tid_string()) == 'string'
	assert ts.ident(ts.tid_nil()) == 'nil'
	assert ts.ident(ts.tid_void()) == 'void'

	ti := ts.add_primitive(.int)
	assert ts.ident(ti) == 'int'
	tu := ts.add_primitive(.untyped_int)
	assert ts.is_untyped(tu)
	assert !ts.is_untyped(ti)
	td := ts.default_type(tu)
	assert ts.ident(td) == 'int'
	tf := ts.default_type(ts.add_primitive(.untyped_float))
	assert ts.ident(tf) == 'f64'

	tp := ts.with_refs(ti, 2)
	assert ts.refs(tp) == 2
	assert ts.is_ref(tp)
	assert ts.ident(tp) == '&&int'
	assert ts.refs(ts.unref(tp)) == 1
	assert ts.refs(ts.ref_up(ti)) == 1
	assert ts.with_refs(ti, 0) == ti

	ta := ts.add_array(ti)
	assert ts.ident(ta) == '[]int'
	tfa := ts.add_fixed_array(ts.tid_string(), 4, 0)
	assert ts.ident(tfa) == '[4]string'
	tm := ts.add_map(ts.tid_string(), ta)
	assert ts.ident(tm) == '#[string][]int'

	fields := []types.TypeField{@allocator: al}
	fields << types.TypeField{ident: 'x', tid: ti}
	fields << types.TypeField{ident: 'y', tid: ts.tid_string()}
	tst := ts.add(types.TypeRec{
		kind: .struct_type
		data: types.TypeData{st: types.StructData{ident: 'Point', fields: fields}}
	})
	assert ts.ident(tst) == 'Point'
	assert ts.has_field(tst, 'x')
	assert !ts.has_field(tst, 'z')
	assert ts.ident(ts.field_type(tst, 'y')) == 'string'

	efields := []types.EnumField{@allocator: al}
	efields << types.EnumField{ident: 'red', value: 0}
	efields << types.EnumField{ident: 'blue', value: 5}
	ten := ts.add(types.TypeRec{
		kind: .enum_type
		data: types.TypeData{en: types.EnumData{ident: 'Color', enum_fields: efields}}
	})
	assert ts.has_field(ten, 'blue')
	assert ts.enum_field_value(ten, 'blue') == 5

	tal := ts.add(types.TypeRec{
		kind: .alias_type
		data: types.TypeData{al: types.AliasData{ident: 'Ints', value_type: ta}}
	})
	assert ts.ident(ts.unwrap_alias(tal)) == '[]int'

	topt := ts.add(types.TypeRec{
		kind: .option
		data: types.TypeData{wrap: types.WrapData{value_type: ti}}
	})
	assert ts.ident(topt) == '?int'
	tres := ts.add(types.TypeRec{
		kind: .result
		data: types.TypeData{wrap: types.WrapData{value_type: ts.tid_void()}}
	})
	assert ts.ident(tres) == '!'
	assert ts.unwrap_option_result(topt) == ti

	tdef := ts.add_deferred('global', 'Later', 0)
	tarr_def := ts.add_array(tdef)
	assert ts.has_deferred(tarr_def)
	assert !ts.has_deferred(ta)

	assert ts.can_be_assigned_to(tu, ti) // untyped int -> int
	assert ts.can_be_assigned_to(tu, tf) // untyped int -> f64
	assert !ts.can_be_assigned_to(ts.tid_string(), ti)
	assert ts.can_be_assigned_to(ts.tid_nil(), tp) // nil -> &&int
	assert !ts.can_be_assigned_to(ts.tid_nil(), ti)
	assert ts.can_be_assigned_to(tal, ta) // alias unwraps

	// fn types
	params := []types.ParamRec{@allocator: al}
	params << types.ParamRec{ident: 'a', tid: ti}
	tfn := ts.add(types.TypeRec{
		kind: .fn_type
		data: types.TypeData{fnt: types.FnData{params: params, return_type: ts.tid_string()}}
	})
	assert ts.ident(tfn) == 'fn (a int) string'
	assert ts.can_be_assigned_to(ts.tid_nil(), tfn)

	arena.free()
	println('ok')
}
