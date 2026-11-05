struct Pv {
	x int
}

fn test_pushed_array_equality() {
	a := []int{}
	b := []int{}
	a << 1
	a << 2
	a << 3
	b << 1
	b << 2
	b << 3
	assert a == b
	b << 4
	assert a != b

	lit :: [1, 2, 3]
	assert a == lit

	big1 := []int{cap: 1}
	big2 := []int{}
	i := 0
	for i < 100 {
		big1 << i
		big2 << i
		i = i + 1
	}
	assert big1 == big2
	big2[99] = 0
	assert big1 != big2

	s1 := []Pv{}
	s2 := []Pv{}
	s1 << Pv{x: 1}
	s2 << Pv{x: 1}
	assert s1 == s2
	s2 << Pv{x: 2}
	assert s1 != s2

	t1 := []string{}
	t2 := []string{}
	t1 << 'a'
	t2 << 'a'
	assert t1 == t2
	t2 << 'b'
	assert t1 != t2
	println('ok')
}
