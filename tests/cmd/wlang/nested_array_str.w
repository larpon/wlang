fn main() {
	a := [[1, 2], [3]]
	println(a.str())

	b := [[[1]], [[2, 3]]]
	println(b.str())

	c := [#{1: 2}, #{3: 4}]
	println(c.str())

	println('a is ${a.str()}')
}
