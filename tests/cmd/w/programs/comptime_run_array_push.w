fn sum() int {
	a := []int{cap: 4}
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
