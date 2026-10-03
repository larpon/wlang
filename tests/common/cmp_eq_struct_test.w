$import cmp

struct Point {
	x int
	y int
}

fn test_struct_equality() {
	p1 := Point{x: 1, y: 2}
	p2 := Point{x: 1, y: 2}
	p3 := Point{x: 1, y: 3}
	assert cmp.eq(p1, p2)
	assert !cmp.eq(p1, p3)
	i1 := 4
	i2 := 4
	i3 := 5
	assert cmp.eq(i1, i2)
	assert !cmp.eq(i1, i3)
	println('${cmp.eq(p1, p2)} ${cmp.eq(p1, p3)}')
}
