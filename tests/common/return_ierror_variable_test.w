fn half(n int) !int {
	if n % 2 != 0 {
		odd_err := error('odd ${n}')
		return odd_err
	}
	return n / 2
}

fn half_again(n int) !int {
	h := half(n) or {
		half_err := err
		return half_err
	}
	return half(h)
}

fn test_return_ierror_variable() {
	assert half(8) or { -1 } == 4
	msg := ''
	odd := half(3) or {
		msg = err.msg()
		-1
	}
	assert odd == -1
	assert msg == 'odd 3'
	assert half_again(8) or { -1 } == 2
	again := half_again(5) or {
		msg = err.msg()
		-1
	}
	assert again == -1
	assert msg == 'odd 5'
}
