$test {
	backends: vm, jit // TODO: C backend has no capturing closures
}

fn mk(n int) fn (int) int {
	return fn [n](m int) int {
		return n + n + m
	}
}

fn mk_once(n int) fn (int) int {
	return fn [n](m int) int {
		return n + m
	}
}

fn mk2(a int, b int) fn (int) int {
	return fn [a, b](m int) int {
		return a + a + b + b + m
	}
}

fn outer(x int) fn () fn () int {
	return fn [x]() fn () int {
		return fn [x]() int {
			return x + x
		}
	}
}

fn test_closure_free_var_used_twice() {
	assert mk(10)(5) == 25 // 10 + 10 + 5

	assert mk_once(3)(4) == 7 // 3 + 4

	assert mk2(3, 4)(1) == 15 // 3 + 3 + 4 + 4 + 1

	assert outer(7)()() == 14 // 7 + 7
}
