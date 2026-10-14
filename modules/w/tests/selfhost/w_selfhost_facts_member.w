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

	ftid := ts.add_fn([]types.ParamRec{@allocator: al}, tid_int, 0)
	fs.insert('global.Pt', facts.ObjectRec{kind: .fn_obj, ident: 'area', tid: ftid})
	assert fs.scope_id_of(stid, 'global') == 'global.Pt'
	fi := fs.resolve_member(stid, 'x', 'global') or { panic('no x') }
	assert fi.kind == .field
	mi := fs.resolve_member(stid, 'area', 'global') or { panic('no area') }
	assert mi.kind == .method
	assert mi.method_scope_id == 'global.Pt.area'
	if _ := fs.resolve_member(stid, 'nope', 'global') {
		panic('should not resolve')
	}
	println('member OK')
	arena.free()
}
