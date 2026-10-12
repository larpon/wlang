enum Color {
	red
	green
}

struct Paint {
	m #[Color]int
}

fn test_map_enum_key_str() {
	m := #{Color.red: 'r', Color.green: 'g'}
	assert m.str() == "#{.red: 'r', .green: 'g'}"
	n := #{Color.green: Color.red}
	assert '${n}' == '#{.green: .red}'
	p := Paint{
		m: #{Color.red: 1}
	}
	assert p.str() == 'Paint {\n  m: #{.red: 1}\n}'
	keys := 0
	for k, _ in m {
		keys = keys + int(k) + 1
	}
	assert keys == 3
	m.free()
	n.free()
	p.m.free()
}
