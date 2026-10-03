cleaned := false

struct Pt {
	x int
	y int
}

fn (p &Pt) sum() ?int {
	if p.x == 0 {
		return none
	}
	return p.x + p.y
}

fn opt(n int) ?int {
	if n > 0 {
		return n * 2
	}
	return none
}

fn res(n int) !int {
	if n < 0 {
		return error('negative')
	}
	return n + 1
}

fn pass_opt(n int) ?int {
	return opt(n)
}

fn pass_res(n int) !int {
	return res(n)
}

fn pass_method(p &Pt) ?int {
	return p.sum()
}

fn pass_opt_in_branch(n int) ?int {
	if n == 42 {
		return opt(n)
	}
	return none
}

fn poly_opt(v $T, ok bool) ?$T {
	if ok {
		return v
	}
	return none
}

fn pass_poly(v $T, ok bool) ?$T {
	return poly_opt(v, ok)
}

fn pass_res_with_defer(n int) !int {
	defer {
		cleaned = true
	}
	return res(n)
}

fn main() {
	assert pass_opt(2) or { -1 } == 4
	assert pass_opt(0) or { -1 } == -1
	assert pass_res(1) or { -1 } == 2
	assert pass_res(-1) or { -1 } == -1

	a := &Pt{x: 2, y: 3}
	b := &Pt{x: 0, y: 3}
	assert pass_method(a) or { -1 } == 5
	assert pass_method(b) or { -1 } == -1

	assert pass_poly(7, true) or { -1 } == 7
	assert pass_poly(7, false) or { -1 } == -1
	assert pass_poly('hi', true) or { 'x' } == 'hi'

	assert pass_opt_in_branch(42) or { -1 } == 84
	assert pass_opt_in_branch(1) or { -1 } == -1

	assert pass_res_with_defer(3) or { -1 } == 4
	assert cleaned
	cleaned = false
	assert pass_res_with_defer(-3) or { -1 } == -1
	assert cleaned
}
