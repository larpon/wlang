fn pick(vals []int, needle int) string {
	if needle in vals {
		return 'yes'
	}
	return 'no'
}

fn test_in_dynamic_array() {
	a := [1, 2, 3]
	assert 2 in a
	assert 1 in a
	assert 3 in a
	assert 5 !in a

	a << 5
	assert 5 in a

	b := []u8{}
	assert 1 !in b
	b << u8(1)
	b << u8(200)
	assert 1 in b
	assert 200 in b
	assert 2 !in b

	s :: ['aa', 'bb']
	assert 'bb' in s
	assert 'cc' !in s
	assert 'b' !in s
	needle :: 'aa'
	assert needle in s

	f :: [1.5, 2.5]
	assert 2.5 in f
	assert 3.5 !in f

	if 2 in a {
		assert true
	} else {
		assert false
	}
	assert pick(a, 3) == 'yes'
	assert pick(a, 42) == 'no'

	if 42 !in a {
		assert true
	} else {
		assert false
	}
}
