fn test_cast_expr_str_method() {
	n :: 65
	assert int(n).str() == '65'
	assert int(-2020).str() == '-2020'
	assert int(0).str() == '0'
	assert u64(7).str() == '7'
	assert u64(18446744073709551615).str() == '18446744073709551615'
	assert u8(255).str() == '255'
	assert i64(-9000000000).str() == '-9000000000'
	assert i8(-128).str() == '-128'
}
