enum Aa {
	x
	y
}

enum Bb {
	x
	y
}

fn pick(s string) Aa {
	b :Aa: if s == 'x' { .x } else { .y }
	return b
}

fn test_enum_shorthand_decl_type_hint() {
	s := 'x'
	a :Aa: .x
	c :Aa: match s {
		'x' { .x }
		else { .y }
	}
	d :Bb: .y
	assert a == Aa.x
	assert pick('x') == Aa.x
	assert pick('z') == Aa.y
	assert c == Aa.x
	assert d == Bb.y
	println('${a} ${c} ${d}')
}
