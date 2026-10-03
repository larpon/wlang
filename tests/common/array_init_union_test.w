union Num {
	i int
	f f64
}

fn test_array_init_union() {
	a := []Num{len: 2, init: Num{i: 7}}
	assert a.len == 2
	assert a[0].i == 7
	assert a[1].i == 7

	// No `init:` so default value should be *first* union field zeroed
	d := []Num{len: 1}
	assert d[0].i == 0
}
