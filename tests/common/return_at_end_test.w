enum Dir {
	up
	down
}

fn sign(a int) int {
	if a > 0 {
		return 1
	} else if a < 0 {
		return -1
	} else {
		return 0
	}
}

fn dir_name(d Dir) string {
	match d {
		.up { return 'up' }
		.down { return 'down' }
	}
}

fn first_even(xs []int) int {
	for {
		for x in xs {
			if x % 2 == 0 {
				return x
			}
		}
		return -1
	}
}

fn must_positive(a int) int {
	if a > 0 {
		return a
	}
	panic('not positive')
}

fn find(a int) ?int {
	if a > 0 {
		return a
	}
	return none
}

fn check(a int) ! {
	if a < 0 {
		return error('negative')
	}
}

fn test_every_path_returns() {
	assert sign(-5) == -1
	assert sign(0) == 0
	assert dir_name(.down) == 'down'
	assert first_even([1, 4]) == 4
	assert first_even([1]) == -1
	assert must_positive(3) == 3
	assert (find(0) or { -1 }) == -1
	check(1) or {
		assert false
	}
}
