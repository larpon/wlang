fn test_map_iteration() {
	m := #{1: 10, 2: 20, 3: 30}

	sum_k := 0
	sum_v := 0
	for k, v in m {
		sum_k += k
		sum_v += v
	}
	assert sum_k == 6
	assert sum_v == 60

	n := 0
	for _, v in m {
		n += v
	}
	assert n == 60
	c := 0
	for k, _ in m {
		c += k
	}
	assert c == 6
	cnt := 0
	for _, _ in m {
		cnt++
	}
	assert cnt == 3

	m.delete(2)
	sum2 := 0
	for k, _ in m {
		sum2 += k
	}
	assert sum2 == 4

	e :: #[int]int{}
	z := 0
	for _, _ in e {
		z++
	}
	assert z == 0

	sm :: #{'a': 'x', 'b': 'y'}
	keys := ''
	vals := ''
	for k, v in sm {
		keys = '${keys}${k}'
		vals = '${vals}${v}'
	}
	assert keys == 'ab'
	assert vals == 'xy'

	lit := 0
	for k, _ in #{7: 1, 8: 2} {
		lit += k
	}
	assert lit == 15

	acc := #[int]int{}
	for k, v in #{1: 2, 3: 4} {
		acc[k] = v
	}
	total := 0
	for k, v in acc {
		total += k + v
	}
	assert total == 10

	println('ok')
}
