enum Color {
	red
	green
}

struct Paint {
	m #[Color]int
}

fn test_map_enum_key_str() {
	m := #{Color.red: 'r', Color.green: 'g'}
	ms := m.str()
	assert ms == "#{.red: 'r', .green: 'g'}"
	context.@allocator.free(ms.str)
	n := #{Color.green: Color.red}
	ns := '${n}'
	assert ns == '#{.green: .red}'
	context.@allocator.free(ns.str)
	p := Paint{
		m: #{Color.red: 1}
	}
	ps := p.str()
	assert ps == 'Paint {\n  m: #{.red: 1}\n}'
	context.@allocator.free(ps.str)
	keys := 0
	for k, _ in m {
		keys = keys + int(k) + 1
	}
	assert keys == 3
	m.free()
	n.free()
	p.m.free()
}
