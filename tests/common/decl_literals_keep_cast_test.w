// Casts in this file are all necessary so CAT must not error, and `wlang fmt` must keep them
struct St {
	a u8
}

fn takes(v u8) u8 {
	return v
}

fn test_decl_literals_keep_cast() {
	m := #{'a': u8(200), 'b': 80}
	assert m['a'] or { 0 } == 200
	assert m['b'] or { 0 } == 80

	s := St{a: u8(200)}
	assert s.a == 200
	assert takes(u8(200)) == 200

	wide :u32: u8(200)
	assert wide == 200
}
