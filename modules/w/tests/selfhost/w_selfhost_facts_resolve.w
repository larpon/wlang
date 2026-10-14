$import mem
$import w.facts
$import w.types

fn main() {
	arena := mem.make_arena(cap: 262144)
	al := arena.allocator()
	ts := types.new_types(al)
	fs := facts.new_facts(ts, al)
	tid_int := ts.add_primitive(.int)
	fields := []types.TypeField{cap: 1, @allocator: al}
	fields << types.TypeField{ident: 'x', tid: tid_int}
	stid := ts.add(types.TypeRec{
		kind: .struct_type
		data: types.TypeData{st: types.StructData{ident: 'Pt', scope_id: 'global', fields: fields}}
	})
	fs.insert('global', facts.ObjectRec{kind: .type_obj, ident: 'Pt', tid: stid})

	tref := ts.add_tref('global.main', 'Pt', 0)
	got := fs.find_type('Pt', 'global.main')
	assert got == stid
	resolved := fs.resolve_type(tref, 'global.main', alias: true)
	assert resolved == stid
	assert ts.kind_of(resolved) == .struct_type
	// alias resolution
	atid := ts.add(types.TypeRec{
		kind: .alias_type
		data: types.TypeData{al: types.AliasData{ident: 'MyInt', value_type: tid_int}}
	})
	fs.insert('global', facts.ObjectRec{kind: .type_obj, ident: 'MyInt', tid: atid})
	aref := ts.add_tref('global', 'MyInt', 0)
	ra := fs.resolve_type(aref, 'global', alias: true)
	assert ts.kind_of(ra) == .primitive
	println('facts OK')
	arena.free()
}
