$import mem

pub struct Table {
	n int
}

pub struct TableSet {
	tables #[string]&Table
}

pub fn (mat &#[string]&Table) set_n(id string, n int, a mem.Allocator) {
	if id in mat {
		t := mat[id] or { return }
		t.n = n
		return
	}
	mat[id] = &Table{n: n, @allocator: a}
}

pub fn (mat #[string]&Table) n_of(id string) int {
	t :: mat[id] or { return -1 }
	return t.n
}

pub fn (mat &#[string]&Table) free_scope(id string) {
	t := mat[id] or { return }
	mem.default_allocator().free(t)
	mat.delete(id)
}

pub fn (mat &#[string]&Table) free_tables() {
	for _, t in mat {
		mem.default_allocator().free(t)
	}
	mat.free()
}

pub fn in_module(h &TableSet) int {
	h.tables.set_n('m', 7, mem.default_allocator())
	return h.tables.n_of('m')
}
