fn ib(n int) int {
	if n < 2 {
		return n
	}
	return n + 1
}

assert ib(35 - 2) + ib(35 - 1) == 69
