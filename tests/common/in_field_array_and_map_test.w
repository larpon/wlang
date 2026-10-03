struct St {
	ints []int
	m    #[int]string
}

fn test_in_field_array_and_map() {
	s := St{}
	s.ints << 3
	s.m[1] = 'one'
	assert 3 in s.ints
	assert 4 !in s.ints
	assert 1 in s.m
	assert 2 !in s.m
	aa := [[1, 2], [3, 4]]
	assert 3 in aa[1]
	assert 3 !in aa[0]
}
