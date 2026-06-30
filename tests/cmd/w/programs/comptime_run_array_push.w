fn sum() int {
	a := []int{cap: 2} // small cap to test that the array can grow
	a << 10
	a << 20
	a << 12
	return a[0] + a[1] + a[2]
}

fn main() {
	r :: $run sum()
	println(r.str())
	assert r == 42
}
