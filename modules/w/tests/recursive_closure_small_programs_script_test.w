count_down_1 :: fn(x int) int {
	if x == 0 {
		return 0
	} else {
		return count_down_1(x - 1)
	}
}

assert count_down_1(1) == 0

count_down_2 :: fn(x int) int {
	if x == 0 {
		return 0
	} else {
		return count_down_2(x - 1)
	}
}

wrapper_2 :: fn() int {
	return count_down_2(1)
}

assert wrapper_2() == 0

wrapper_3 :: fn() int {
	count_down :: fn(x int) int {
		if x == 0 {
			return 0
		} else {
			return count_down(x - 1)
		}
	}
	return count_down(1)
}

assert wrapper_3() == 0
