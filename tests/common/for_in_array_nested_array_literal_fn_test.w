fn pair_sum(x int) int {
	inner := [x, x * 10]
	return inner[0] + inner[1]
}

fn test_for_in_array_nested_array_literal_fn() {
	sum := 0
	for x in [10, 20, 30] {
		y := x
		inner := [y, y * 10]
		sum += inner[0] + inner[1]
		sum += pair_sum(x)
	}
	assert sum == 1320
	println(sum)
}
