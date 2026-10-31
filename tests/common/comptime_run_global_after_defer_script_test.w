fn base() int {
	return 3
}

defer {
	assert after == 6
}

after := base() * 2

fn use_after() int {
	return after + 1
}

assert $run use_after() == 7
assert after == 6
