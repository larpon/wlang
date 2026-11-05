calls := 0

fn g() int {
	calls = calls + 1
	return 2
}

fn test_array_init_in_else_if_prelude() {
	if 1 == 1 {
		println('first')
	} else if [1, 2].len == g() {
		assert false
	}
	assert calls == 0

	if 1 == 0 {
		assert false
	} else if [1, 2].len == g() {
		println('second')
	}
	assert calls == 1

	n :: 3
	if [9].len == n {
		assert false
	} else if [8, 7].len == n {
		assert false
	} else if [1, 2, 3].len == n {
		println('third')
	} else {
		assert false
	}
	x := if [9].len == n { 'a' } else if [1, 2, 3].len == n { 'b' } else { 'c' }
	assert x == 'b'
	println(x)
}
