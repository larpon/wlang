fn cur(buffer []u8, index int) u8 {
	return buffer[index] or { `\0` }
}

fn pick(f [3]int, i int) int {
	return f[i] or { -1 }
}

fn test_array_index_or_block() {
	a :: [1, 2, 3]
	assert a[1] or { 42 } == 2
	assert a[5] or { 42 } == 42
	assert a[-1] or { 42 } == 42

	n :: 1
	hits := 0
	v :: a[n + 10] or {
		hits = hits + 1
		99
	}
	assert v == 99
	assert hits == 1
	assert a[n] or { 99 } == 2
	assert hits == 1

	buf := [u8(65), 66, 67]
	assert cur(buf, 0) == `A`
	assert cur(buf, 2) == `C`
	assert cur(buf, 3) == `\0`
	assert cur(buf, -1) == `\0`

	f :[3]int: [10, 20, 30]
	assert pick(f, 0) == 10
	assert pick(f, 2) == 30
	assert pick(f, 3) == -1
	assert pick(f, -2) == -1
}
