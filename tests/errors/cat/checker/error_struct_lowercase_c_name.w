struct c_pair {
	a int
	b int
}

fn main() {
	v := c_pair{a: 1, b: 2}
	assert v.a == 1
}
