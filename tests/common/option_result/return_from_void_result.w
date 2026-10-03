fn early(n int) ! {
	if n == 0 {
		return
	}
	if n < 0 {
		return error('negative')
	}
	if n > 100 {
		return
	}
}

fn nested(n int) ! {
	early(n)!
	return
}

fn deep(n int) ! {
	nested(n)!
}

fn doubled(n int) !int {
	early(n)!
	return n * 2
}

fn succeeds(n int) bool {
	early(n) or { return false }
	return true
}

fn deep_succeeds(n int) bool {
	deep(n) or { return false }
	return true
}

fn main() {
	assert succeeds(0)
	assert succeeds(5)
	assert succeeds(200)
	assert !succeeds(-1)

	assert deep_succeeds(0)
	assert deep_succeeds(7)
	assert !deep_succeeds(-3)

	assert doubled(0) or { -1 } == 0
	assert doubled(21) or { -1 } == 42
	assert doubled(-1) or { -1 } == -1
}
