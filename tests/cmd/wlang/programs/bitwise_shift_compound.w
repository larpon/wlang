fn main() {
	a := 1 << 4
	b := a >> 2
	println(a)
	println(b)
	println(a | b)
	println(a & b)
	println(a ^ b)
	println(~0)
	println((1 << 4) | (1 << 4 >> 2))
	println((5 & 3) ^ (5 | 3))
	println(1 << (2 + 3))
	println(~(5 & 0))
}
