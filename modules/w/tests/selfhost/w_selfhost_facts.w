$import mem
$import w.facts

fn main() {
	arena := mem.make_arena(cap: 262144)
	al := arena.allocator()
	f := facts.new_facts(nil, al)

	assert f.cur_scope_id() == 'global.main'
	f.scope_enter('main')
	assert f.cur_scope_id() == 'global.main.main'
	f.scope_leave()
	assert f.cur_scope_id() == 'global.main'

	assert f.insert('global', facts.ObjectRec{
		kind:  .var_obj
		ident: 'x'
		tid:   7
	})
	assert !f.insert('global', facts.ObjectRec{kind: .var_obj, ident: 'x'})

	r := f.find_in_scope('x', 'global')
	assert r.found()
	assert f.object_at(r.si, r.oi).tid == 7
	assert !f.find_in_scope('y', 'global').found()
	assert !f.find_in_scope('x', 'global.main').found()

	assert f.update('global', facts.ObjectRec{
		kind:  .var_obj
		ident: 'x'
		tid:   9
	})
	r2 := f.find_in_scope('x', 'global')
	assert f.object_at(r2.si, r2.oi).tid == 9
	assert !f.update('global', facts.ObjectRec{kind: .var_obj, ident: 'nope'})

	assert f.insert('global.main', facts.ObjectRec{
		kind:  .fn_obj
		ident: 'helper'
	})
	rw := f.find_object('x', 'global.main.main')
	assert rw.found()
	assert f.object_at(rw.si, rw.oi).ident == 'x'
	rh := f.find_object('helper', 'global.main.main')
	assert rh.found()
	assert f.object_at(rh.si, rh.oi).kind == .fn_obj
	assert !f.find_object('ghost', 'global.main.main').found()

	assert facts.parent_scope_id('global.main.main') == 'global.main'
	assert facts.parent_scope_id('global') == ''

	arena.free()
	println('ok')
}
