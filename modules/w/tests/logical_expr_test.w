fn test_logical_expr_complex() {
	assert 1 < 2 && 100 + 1 == 101 && true
	assert 1 < 2 && 100 + 1 == 100 || 100 + 1 == 101
}

fn test_logical_expr_more_than_2() {
	assert true && true && true
	assert (true && true && false) == false
	assert true && (false || true)
}
