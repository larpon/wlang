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

fn main() {
	v := pair_t{a: 3, b: 4}
	assert $sizeof(pair_t) == 8
	assert sum(&v) == 7
	println('${sum(&v)}')
}
