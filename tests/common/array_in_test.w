fn test_array_in() {
	assert 2 in [1, 2, 3]
	assert 9 !in [1, 2, 3]

	ch :: `x`
	assert ch in [3]u8{`a`, `b`, `x`}
	assert `z` !in [3]u8{`a`, `b`, `x`}

	assert 5 in [5]
	assert 6 !in [5]

	n :: 2
	assert n + 1 in [1, 2, 3]
	assert n + 9 !in [1, 2, 3]

	assert 1 in [1, 2] && 2 in [2, 3]
	assert 5 in [1, 2] || 2 in [2, 3]
	assert 5 !in [1, 2] && 9 !in [2, 3]

	assert 1 !in []int{}
	assert !(5 in []int{})
	assert 'x' !in []string{}
}
