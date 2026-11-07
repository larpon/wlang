pub fn total(xs []int) int {
	sum := 0
	for x in xs {
		sum += x
	}
	return sum
}

pub fn compiled_total() int {
	return $run total([1, 2, 3])
}

pub fn triple(n int) int {
	return n * 3
}

pub fn compiled_triple() int {
	return $run triple(4)
}
