count := 0

fn bump(c &int) int {
	defer {
		*c = *c + 1
	}
	return 1
}

fn two_defers(c &int) int {
	defer {
		*c = *c + 2
	}
	defer {
		*c = *c + 4
	}
	return 3
}

fn nested_closure(c &int) int {
	defer {
		*c = *c + 10
	}
	f :: fn(inner &int) int {
		defer {
			*inner = *inner + 100
		}
		return 2
	}
	return f(c) + 1
}

defer {
	assert count == 120
}

assert bump(&count) == 1
assert count == 1
assert two_defers(&count) == 3
assert count == 7
assert nested_closure(&count) == 3
assert count == 117
count = count + 3
assert count == 120
