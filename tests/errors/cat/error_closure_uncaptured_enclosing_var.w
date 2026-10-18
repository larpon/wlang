new_adder :: fn(a int, b int) fn (int) int {
	c :: a + b
	return fn(d int) {
		return c + d
	}
}

adder :: new_adder(1, 2)
adder(8)
