fn test_nested_maps() {
	mm := #{1: #{2: 3}}
	inner := mm[1]
	assert inner[2] == 3
	assert mm[1][2] == 3

	ma := #{1: [10, 20, 30]}
	av := ma[1]
	assert av[1] == 20
	assert ma[1][2] == 30

	am := [#{5: 50}, #{6: 60}]
	am0 := am[0]
	assert am0[5] == 50
	assert am[0][5] == 50
	assert am[1][6] == 60

	deep := #{1: #{2: #{3: 4}}}
	d1 := deep[1]
	d2 := d1[2]
	assert d2[3] == 4
	assert deep[1][2][3] == 4

	sm := #{'a': #{'b': 1}}
	assert sm['a']['b'] == 1

	mm[1][2] = 99
	mm[1][7] = 70
	g := mm[1]
	assert g[2] == 99
	assert g[7] == 70
	assert mm[1][2] == 99

	am[0][5] = 500
	assert am[0][5] == 500
	deep[1][2][3] = 88
	assert deep[1][2][3] == 88
}
