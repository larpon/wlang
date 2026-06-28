fn fib(n int) int {
	if n < 2 {
		return n
	}
	return fib(n - 2) + fib(n - 1)
}

println(fib(27)) // TODO: using e.g. 35 here is slow...
