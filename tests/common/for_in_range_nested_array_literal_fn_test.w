fn row_sum(x int) int {
	inner := [x, x * 10]
	return inner[0] + inner[1]
}

fn test_for_in_range_nested_array_literal_fn() {
	sum := 0
	for x in 0..3 {
		inner := [x, x * 10]
		sum += inner[0] + inner[1]
		sum += row_sum(x)
	}
	assert sum == 66
	println(sum)
}
