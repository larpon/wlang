fn test_decl_order_mixed() {
	assert greet() == seven * 2 + base
	assert sum_pair() == twice(seven) + base
	assert twice(base) == base + base
	assert via_run == twice(seven)
}

fn greet() int {
	return sum_pair()
}

via_run :: $run twice(seven)

fn sum_pair() int {
	return twice(seven) + base
}

base :: derived

derived :: 3

fn twice(x int) int {
	return x + x
}

seven :: 7
