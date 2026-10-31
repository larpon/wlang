fn sum(xs []int) int {
	total := 0
	for _, x in xs {
		total += x
	}
	return total
}

pub sum_const :: $run sum([4, 5, 6])
