struct Rec {
	v int
	s string
}

fn double(r &Rec, x int) int {
	defer {
		// `$returned` contain the function's return value *inside* `defer` blocks
		r.v = $returned
	}
	return x + x
}

fn pick(r &Rec, flag bool) int {
	defer {
		r.v = $returned
	}
	if flag {
		return 1
	}
	return 2
}

fn last_name(r &Rec) string {
	defer {
		r.s = $returned
	}
	return 'hi'
}

fn fn_mode(r &Rec, x int) int {
	if x > 0 {
		defer(fn) {
			r.v = $returned * 10
		}
	}
	return x + 1
}

fn test_defer_returned() {
	r := &Rec{v: 0, s: ''}
	assert double(r, 21) == 42
	assert r.v == 42
	assert pick(r, true) == 1
	assert r.v == 1
	assert pick(r, false) == 2
	assert r.v == 2
	assert last_name(r) == 'hi'
	assert r.s == 'hi'
	assert fn_mode(r, 4) == 5
	assert r.v == 50
	println('ok')
}
