fn add_one(x int) int {
	return x + 1
}

fn add_two(x int) int {
	return x + 2
}

struct Mapper {
	apply fn (int) int
}

fn test_fn_as_value_named() {
	hh :: add_one
	assert hh(10) == 11

	m1 := Mapper{apply: add_one}
	m2 := Mapper{apply: add_two}
	assert m1.apply(5) == 6
	assert m2.apply(5) == 7
}
