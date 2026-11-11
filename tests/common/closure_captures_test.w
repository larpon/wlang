$test {
	backends: vm, jit // the C backend has no capturing closures
}

fn mk1(a int) fn (int) int {
	return fn [a](m int) int {
		return a + m
	}
}

fn mk2(a int, b int) fn (int) int {
	return fn [a, b](m int) int {
		return a + b + m
	}
}

fn test_one_capture() {
	assert mk1(3)(4) == 7
}

fn test_two_captures() {
	assert mk2(1, 2)(3) == 6
}
