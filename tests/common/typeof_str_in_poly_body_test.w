fn probe(v $T) string {
	ti := $typeof(T)
	return '${ti.kind.str()} ${ti.name} ${ti.size}'
}

fn test_typeof_str_in_poly_body() {
	assert probe(42) == '.primitive int 4'
	assert probe('x') == '.string string ${2 * $sizeof(&void)}'
	println(probe(42))
	println(probe('x'))
}
