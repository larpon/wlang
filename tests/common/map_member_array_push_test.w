$import mem

struct Graph {
	edges #[string][]string
}

fn (g &Graph) add(id string, deps []string) {
	if id !in g.edges {
		g.edges[id] = []string{@allocator: mem.default_allocator()}
	}
	for _, dep in deps {
		g.edges[id] << dep
	}
}

fn test_map_member_array_push() {
	al := mem.default_allocator()
	g := &Graph{
		edges: #[string][]string{@allocator: al}
	}
	keys := []string{@allocator: al}
	for i := 0; i < 100; i++ {
		keys << 'k${i}'@(al)
	}
	for _, k in keys {
		g.add(k, ['a', 'b'])
	}
	total := 0
	for _, k in keys {
		total += g.edges[k].len
	}
	println(g.edges.len)
	println(total)
	for _, k in keys {
		g.edges[k].free()
		al.free(k.str)
	}
	g.edges.free()
	keys.free()
	al.free(g)
}
