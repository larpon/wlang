struct Point {
	x int
	y int = 7
}

fn test_fixed_array_of_struct() {
	ps := [3]Point{}
	assert ps.len == 3
	assert ps[0].x == 0
	assert ps[0].y == 7
	assert ps[2].x == 0
	assert ps[2].y == 7

	qs := [4]Point{init: Point{x: 1, y: 2}}
	assert qs.len == 4
	assert qs[0].x == 1
	assert qs[0].y == 2
	assert qs[3].x == 1
	assert qs[3].y == 2

	rs := [3]Point{Point{x: 9, y: 9}}
	assert rs[0].x == 9
	assert rs[0].y == 9
	assert rs[1].x == 0
	assert rs[1].y == 7
	assert rs[2].x == 0
	assert rs[2].y == 7
}
