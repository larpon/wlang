fn pick(ok bool) ?int {
	if !ok {
		return none
	}
	return 3
}

pub fn probe() int {
	x :: pick(true)
	if v := x {
		return v
	}
	return 0
}
