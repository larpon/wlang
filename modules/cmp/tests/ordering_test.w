$import cmp

fn test_ordering() {
	assert cmp.lt(1, 2)
	assert !cmp.lt(2, 2)
	assert cmp.le(2, 2)
	assert !cmp.le(3, 2)
	assert cmp.gt(2, 1)
	assert !cmp.gt(2, 2)
	assert cmp.ge(2, 2)
	assert !cmp.ge(1, 2)
	assert cmp.lt(1.5, 2.5)
	assert cmp.ge(2.5, 1.5)
}
