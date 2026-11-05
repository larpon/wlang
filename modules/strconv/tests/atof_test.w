$import strconv

fn expect_f64(s string, want f64) {
	got :: strconv.atof64(s) or { panic('atof64("${s}") failed: ${err.msg()}') }
	assert got == want
}

fn expect_error(s string) {
	strconv.atof64(s) or {
		assert err.msg().len > 0
		return
	}
	panic('atof64("${s}") should have failed')
}

fn test_atof() {
	expect_f64('0', 0.0)
	expect_f64('1', 1.0)
	expect_f64('-1', -1.0)
	expect_f64('42', 42.0)
	expect_f64('+7', 7.0)
	expect_f64('0.25', 0.25)
	expect_f64('-2.75', -2.75)
	expect_f64('3.14', 3.14)
	expect_f64('0.3', 0.3)
	expect_f64('.5', 0.5)
	expect_f64('1e3', 1000.0)
	expect_f64('1E2', 100.0)
	expect_f64('1e+2', 100.0)
	expect_f64('1e-2', 0.01)
	expect_f64('2.5e-2', 0.025)
	expect_f64('-1.5e10', -15000000000.0)
	expect_f64('123456789012345', 123456789012345.0)
	expect_f64(' 5', 5.0)

	// under/overflow
	big :: strconv.atof64('1e310') or { panic(err.msg()) }
	assert big > 1.0e308
	small :: strconv.atof64('-1e310') or { panic(err.msg()) }
	assert small < -1.0e308
	expect_f64('1e-400', 0.0)
	expect_f64('-0.0', 0.0)

	// subnormal
	tiny :: strconv.atof64('1e-320') or { panic(err.msg()) }
	assert tiny > 0.0
	assert tiny < 1.0e-319

	// errors
	expect_error('')
	expect_error('abc')
	expect_error('12x')
	expect_error('5 ')

	// extra characters allowed on request
	loose :: strconv.atof64('12x', allow_extra_chars: true) or { panic(err.msg()) }
	assert loose == 12.0
}
