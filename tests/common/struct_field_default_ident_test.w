k :: 7

struct St {
	x int = k
}

fn test_struct_field_default_ident() {
	s := St{}
	assert s.x == 7
}
