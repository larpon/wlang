// GOAL 2
a :: 1
b :: 2

// Capturing a and b is unnecessary
first_local :: fn [a, b]() fn () int {
	c :: 3
	d :: 4
	v :: a + b + c + d
	second_local :: fn [c, d]() int {
		e :: 5
		f :: 6
		return a + b + c + d + e + f
	}
	return second_local
}

first_local()()
