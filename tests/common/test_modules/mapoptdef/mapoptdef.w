$import mem

pub struct Table {
	vals #[int]int
}

pub struct Registry {
	tables #[string]&Table
}

pub fn (mat #[string]&Table) get(key string, id int) ?int {
	if !(key in mat) {
		return none
	}
	t :: mat[key]
	if !(id in t.vals) {
		return none
	}
	return t.vals[id]
}

pub fn new_registry(al mem.Allocator) &Registry {
	t := &Table{
		vals:       #[int]int{@allocator: al}
		@allocator: al
	}
	t.vals[1] = 42
	r := &Registry{
		tables:     #[string]&Table{@allocator: al}
		@allocator: al
	}
	r.tables['a'] = t
	return r
}

pub fn (r &Registry) free(al mem.Allocator) {
	for _, t in r.tables {
		t.vals.free()
		al.free(t)
	}
	r.tables.free()
	al.free(r)
}
