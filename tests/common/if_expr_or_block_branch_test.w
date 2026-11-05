fn pick(i int) ?int {
	if i < 0 {
		return none
	}
	return i * 10
}

fn choose(cond bool) int {
	x :: if cond {
		1
	} else {
		pick(-1) or { return -7 }
	}
	return x
}

fn choose_ok(cond bool) int {
	x :: if cond {
		pick(4) or { return -1 }
	} else {
		2
	}
	return x
}

fn test_if_expr_or_block_branch() {
	println(choose(true))
	println(choose(false))
	println(choose_ok(true))
	println(choose_ok(false))
	assert choose(true) == 1
	assert choose(false) == -7
	assert choose_ok(true) == 40
	assert choose_ok(false) == 2
}
