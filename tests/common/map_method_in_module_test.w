$import mem
$import './test_modules/mapmethodmod' as mapmod

fn test_map_method_in_module() {
	h := mapmod.TableSet{}
	h.tables.set_n('a', 1, mem.default_allocator())
	h.tables.set_n('b', 2, mem.default_allocator())
	h.tables.set_n('a', 3, mem.default_allocator())
	assert h.tables.n_of('a') == 3
	assert h.tables.n_of('x') == -1
	assert mapmod.in_module(&h) == 7
	h.tables.free_scope('b')
	assert h.tables.n_of('b') == -1
	t := h.tables
	assert t.n_of('m') == 7
	h.tables.free_tables()
	println('ok')
}
