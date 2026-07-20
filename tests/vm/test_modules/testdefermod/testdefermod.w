pub fn bump_in_defer(c &int, ok bool) !int {
	defer {
		*c = *c + 1
	}
	if !ok {
		return error('nope', code: 4)
	}
	return 10
}

pub fn propagate(c &int, ok bool) !int {
	defer {
		*c = *c + 10
	}
	n := bump_in_defer(c, ok)!
	return n + 1
}
