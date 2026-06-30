fn build() int {
	m := #{1: 10, 2: 20}
	return m[2]
}

fn main() {
	r :: $run build()
	println(r.str())
	assert r == 20
}
