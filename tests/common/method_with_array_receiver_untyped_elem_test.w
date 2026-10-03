fn (a []int) mysum() int {
	total := 0
	for i := 0; i < a.len; i++ {
		total = total + a[i]
	}
	return total
}

fn (a []int) at(i int) int {
	return a[i]
}

fn test_method_with_array_receiver_untyped_elem() {
	a := [10, 20, 30]
	assert a.mysum() == 60
	assert a.at(1) == 20
}
