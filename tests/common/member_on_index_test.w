struct Point {
	x int
	y int
}

struct Inner {
	v int
}

struct Outer {
	inner Inner
	tag   string
}

fn test_member_on_index() {
	a :: [Point{x: 1, y: 2}, Point{x: 3, y: 4}]
	assert a[0].x == 1
	assert a[0].y == 2
	assert a[1].x == 3
	assert a[1].y == 4

	sum :: a[0].x + a[1].y
	assert sum == 5

	p1 :: &Point{x: 10, y: 20}
	p2 :: &Point{x: 30, y: 40}
	h :: [p1, p2]
	assert h[0].x == 10
	assert h[1].y == 40

	o :: [
		Outer{inner: Inner{v: 42}, tag: 'first'},
		Outer{inner: Inner{v: 99}, tag: 'second'},
	]
	assert o[0].inner.v == 42
	assert o[1].inner.v == 99
	assert o[0].tag == 'first'
	assert o[1].tag == 'second'

	i :: 1
	assert a[i].x == 3
	assert a[i - 1].y == 2

	println('ok')
}
