fn size_or_min(size int) u64 {
	return u64(if size < 8 { 8 } else { size })
}

fn test_if_expr_branches_of_other_int_types() {
	assert size_or_min(3) == 8
	assert size_or_min(12) == 12
	small :: i8(-3)
	wide :: i64(if small < 0 { small } else { 100 })
	assert wide == -3
}
