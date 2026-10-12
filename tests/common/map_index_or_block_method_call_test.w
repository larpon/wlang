struct Reg {
	n int
}

fn (r &Reg) ident(id int) string {
	return 'id${id}'
}

struct Lookup {
	reg &Reg
	m   #[string]int
}

fn (l &Lookup) find(key string) int {
	return l.m[key] or { l.reg.ident(42).len }
}

fn test_map_index_or_block_method_call() {
	r := &Reg{}
	m := #[string]int{}
	m['a'] = 7
	v := m['x'] or { r.ident(3).len }
	assert v == 3
	w := m['a'] or { r.ident(3).len }
	assert w == 7
	u := m['y'] or {
		s := r.ident(123)
		n := s.len + 1
		context.@allocator.free(s.str)
		n
	}
	assert u == 6
	l := &Lookup{
		reg: r
		m:   m
	}
	assert l.find('a') == 7
	assert l.find('b') == 4
	context.@allocator.free(l)
	m.free()
	context.@allocator.free(r)
}
