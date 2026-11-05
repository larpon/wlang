one :: fn() int {
	return 1
}

two :: fn() int {
	r :: one()
	return r + r
}

three :: fn(a fn () int) int {
	return a() + 1
}

assert three(two) == 3
