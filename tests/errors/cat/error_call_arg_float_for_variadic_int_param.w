fn total(xs ...int) int {
	s := 0
	for x in xs {
		s = s + x
	}
	return s
}

fn main() {
	d := 2.5
	n := total(1, d, 3)
	println('${n}')
}
