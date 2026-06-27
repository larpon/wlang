fn main() {
	x := 0
	p := &x
	acc := 0
	n := 0
	for n < @d.iters {
		acc = acc + n
		n = n + 1
	}
	*p = acc
	println(*p)
}
