$if @os.linux {
	@[typedef]
	struct pair_t {
		a int
		b int
	}
} $else {
	@[typedef]
	struct pair_t {
		a int
		b int
	}
}

fn sum(p &pair_t) int {
	return p.a + p.b
}

fn test_comptime_if_with_typedef_struct_declared() {
	v := pair_t{a: 3, b: 4}
	assert $sizeof(pair_t) == 8
	assert sum(&v) == 7
	println('${sum(&v)}')
}
