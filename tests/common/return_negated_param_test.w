fn iabs(x int) int {
	if x < 0 {
		return -x
	}
	return x
}

fn neg_i32(x i32) i32 {
	return -x
}

fn test_return_negated_param() {
	assert iabs(-5) == 5
	assert iabs(5) == 5
	assert iabs(0) == 0
	assert neg_i32(i32(3)) == i32(-3)
	assert neg_i32(i32(-3)) == i32(3)
}
