struct Point {
	x int
	y int = 7
}

fn test_fixed_array_partial_and_trailing_comma() {
	a := [3]Point{Point{x: 9, y: 9}, Point{x: 1, y: 2}}
	assert a[0].x == 9
	assert a[0].y == 9
	assert a[1].x == 1
	assert a[1].y == 2
	assert a[2].x == 0
	assert a[2].y == 7

	b := [3]Point{Point{x: 1, y: 2}, Point{x: 3, y: 4}, Point{x: 5, y: 6}}
	assert b[0].x == 1
	assert b[1].x == 3
	assert b[2].x == 5
	assert b[2].y == 6

	c := [3]Point{Point{x: 1, y: 2}, Point{x: 3, y: 4}, Point{x: 5, y: 6}}
	assert c[2].x == 5
	assert c[2].y == 6

	d := [4]int{10, 20}
	assert d[0] == 10
	assert d[1] == 20
	assert d[2] == 0
	assert d[3] == 0

	e := [4]int{1, 2, 3, 4}
	assert e[0] == 1
	assert e[3] == 4
}
