fn fill(p &[5]int, value int) {
	for i in 0..5 {
		p[i] = value
	}
}

fn test_fixed_array_pointer() {
	p := &[5]int{1, 2, 3, 4, 5}
	assert p.len == 5
	assert p[0] == 1
	assert p[4] == 5

	fill(p, 42)
	assert p[0] == 42
	assert p[1] == 42
	assert p[2] == 42
	assert p[3] == 42
	assert p[4] == 42
}
