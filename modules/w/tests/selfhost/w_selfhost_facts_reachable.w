$import mem
$import w
$import w.facts
$import w.types

fn main() {
	arena := mem.make_arena(cap: 262144)
	al := arena.allocator()
	f := facts.new_facts(nil, al)

	f.access_table.set_access('global', 1, facts.Access{
		kind:            .fn_call
		parent_scope_id: 'global.main'
		target_scope_id: 'global.helper'
		contrib:         facts.Usage{rt_calls: 1}
	}, al)
	f.access_table.set_access('global', 2, facts.Access{
		kind:            .fn_call
		parent_scope_id: 'global.helper'
		target_scope_id: 'global.deep'
		contrib:         facts.Usage{rt_calls: 1}
	}, al)

	f.access_table.set_access('global', 3, facts.Access{
		kind:            .fn_call
		parent_scope_id: 'global.unused'
		target_scope_id: 'global.orphan'
		contrib:         facts.Usage{rt_calls: 1}
	}, al)

	f.access_table.set_access('global.mod', 4, facts.Access{
		kind:            .method
		parent_scope_id: 'global.main'
		target_scope_id: 'global.Pt.len'
		method_scope_id: 'global.Pt.len'
		contrib:         facts.Usage{rt_calls: 1}
	}, al)

	a1 := f.access_table.access_of('global', 1) or {
		panic('expected an access for expression 1')
	}
	assert a1.kind == .fn_call
	assert a1.target_scope_id == 'global.helper'
	assert a1.contrib.rt_calls == 1
	if _ := f.access_table.access_of('global', 99) {
		panic('expression 99 has no access')
	}
	if _ := f.access_table.access_of('global.nope', 1) {
		panic('there is no table for `global.nope`')
	}

	assert f.access_table.is_method_needed('global.Pt.len')
	assert !f.access_table.is_method_needed('global.Pt.cap')

	f.access_table.add_synthetic('global', facts.Access{
		kind:            .fn_call
		parent_scope_id: 'global'
		target_scope_id: 'global.main'
		contrib:         facts.Usage{rt_calls: 1}
	}, al)

	decl_keys := #[string]bool{@allocator: al}
	decl_keys['global.main'] = true
	decl_keys['global.helper'] = true
	decl_keys['global.deep'] = true
	decl_keys['global.unused'] = true
	decl_keys['global.orphan'] = true

	roots := []string{@allocator: al}
	reachable := f.reachable_decls(decl_keys, roots)

	assert 'global.main' in reachable
	assert 'global.helper' in reachable
	assert 'global.deep' in reachable

	assert !('global.unused' in reachable)
	assert !('global.orphan' in reachable)

	roots2 := []string{@allocator: al}
	roots2 << 'global.unused'
	reachable2 := f.reachable_decls(decl_keys, roots2)
	assert 'global.unused' in reachable2
	assert 'global.orphan' in reachable2

	ts := types.new_types(al)
	f.types_reg = ts
	params := []types.ParamRec{@allocator: al}
	fn_tid := ts.add_fn(params, ts.add_primitive(.int), 0)
	assert f.insert('global', facts.ObjectRec{
		kind:  .fn_obj
		ident: 'helper'
		tid:   fn_tid
	})
	assert f.insert('global', facts.ObjectRec{
		kind:  .fn_obj
		ident: 'main'
		tid:   fn_tid
	})
	assert f.insert('global', facts.ObjectRec{
		kind:  .fn_obj
		ident: 'deep'
		tid:   fn_tid
	})
	assert f.insert('global', facts.ObjectRec{
		kind:  .fn_obj
		ident: 'unused'
		tid:   fn_tid
	})
	assert f.insert('global', facts.ObjectRec{
		kind:  .fn_obj
		ident: 'orphan'
		tid:   fn_tid
	})

	assert f.insert('global.Pt', facts.ObjectRec{
		kind:  .fn_obj
		ident: 'len'
		tid:   fn_tid
	})

	f.update_usage('global.main', 'global.deep', facts.Usage{rt_calls: 1})
	call_s := f.calls()
	assert 'global.helper' in call_s
	assert call_s['global.helper'].rt_calls == 1
	assert !call_s['global.helper'].is_recursive

	assert call_s['global.deep'].rt_calls == 2

	id1 := f.register_input(w.Input{source: '${@code.root}/w_selfhost_facts_reachable.w', type: .file})
	id2 := f.register_input(w.Input{source: '${@code.root}/w_selfhost_facts_reachable.w', type: .file})
	assert id1 == w.InputId(u16(1))
	assert id2 == id1
	input := f.get_input(id1) or { panic('input 1 is registered') }
	assert input.type == .file
	if _ := f.get_input(w.InputId(u16(7))) {
		panic('there is no input 7')
	}
	assert f.code_root() == @code.root

	call_s.free()
	params.free()
	reachable.free()
	reachable2.free()
	roots.free()
	roots2.free()
	decl_keys.free()
	f.free()
	arena.free()
	println('ok')
}
