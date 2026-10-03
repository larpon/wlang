fn test_for_continue_many_loops() {
	c1 := 0
	for j := 0; j < 5; j = j + 1 {
		if j == 2 {
			continue
		}
		c1 += 1
	}
	assert c1 == 4

	c2 := 0
	for n in 0..5 {
		if n == 4 {
			continue
		}
		c2 += 1
	}
	assert c2 == 4

	c3 := 0
	k := 0
	for k < 5 {
		k += 1
		if k == 3 {
			continue
		}
		c3 += 1
	}
	assert c3 == 4

	count := 0
	for i in 0..3 {
		for jj in 0..3 {
			if jj == 1 {
				continue
			}
			count += 1
		}
	}
	assert count == 3 * 2

	count2 := 0
	for i2 in 0..3 {
		if i2 == 0 {
			continue
		}
		for j2 in 0..3 {
			if j2 == 2 {
				continue
			}
			count2 += 1
		}
	}
	assert count2 == 2 * 2
}
