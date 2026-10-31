fn double_positive(n int) !int {
	if n < 0 {
		return error('negative ${n}')
	}
	return n * 2
}

fn test_or_block_value_println_err() {
	x := double_positive(-2) or {
		println(err)
		-1
	}
	assert x == -1
}

fn test_or_block_stmt_println_err() {
	msg := ''
	double_positive(-4) or {
		println(err)
		msg = '${err}'
	}
	assert msg.contains('negative -4')
}

fn test_nested_or_block_println_err() {
	z := double_positive(-5) or {
		y := double_positive(-6) or {
			println(err)
			-6
		}
		println(err)
		assert err.msg() == 'negative -5'
		y
	}
	assert z == -6
}
