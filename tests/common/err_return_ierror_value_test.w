fn make_ierror(msg string, code int) IError {
	return IError{
		code:    code
		message: msg
	}
}

fn check_letter(c u8) ! {
	if c != `t` {
		return make_ierror('bad letter', 7)
	}
}

fn check_positive(n int) !int {
	if n < 0 {
		return make_ierror('negative', 2)
	}
	return n
}

fn test_return_ierror_value_with_value() {
	a :: check_positive(-1) or {
		assert err.msg() == 'negative'
		err.code
	}
	assert a == 2
	b :: check_positive(5) or { -1 }
	assert b == 5
}

fn test_return_ierror_value_without_value() {
	check_letter(`t`) or {
		assert false
	}
	is_error := false
	check_letter(`x`) or {
		assert err.msg() == 'bad letter'
		assert err.code == 7
		is_error = true
	}
	assert is_error
}
