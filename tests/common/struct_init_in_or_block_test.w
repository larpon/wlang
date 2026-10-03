struct St {
	a []u8
}

fn get(ok bool) !St {
	if ok {
		return St{}
	}
	return error('nope')
}

fn test_struct_init_in_or_block() {
	s := get(false) or { St{} }
	assert s.a.len == 0
	t := get(false) or { St{a: [u8(1), 2, 3]} }
	assert t.a.len == 3
	assert t.a[2] == 3
	ok := get(true) or { St{a: [u8(9)]} }
	assert ok.a.len == 0
	println('ok')
}
