$import mem.leak

struct Point {
	x int
	y int
}

fn test_array_slice_view() {
	xs := [1, 2, 3, 4, 5]
	v := xs.slice_view(1, 4)
	assert v.len == 3
	assert v[0] == 2
	assert v[2] == 4
	v[1] = 30
	assert xs[2] == 30
	e :: xs.slice_view(2, 2)
	assert e.len == 0
	all :: xs.slice_view(0, xs.len)
	assert all == xs
	xs.free()
}

fn test_array_slice_clone() {
	la := leak.make_allocator()
	al :: la.allocator()
	xs := []int{@allocator: al}
	for i in 0..5 {
		xs << i
	}
	c := xs.slice_clone(1, 4, al)
	assert c.len == 3
	assert c == [1, 2, 3]
	c[0] = 10
	assert xs[1] == 1
	c << 4
	assert c.len == 4
	e := xs.slice_clone(5, 5, al)
	assert e.len == 0
	c.free()
	e.free()
	xs.free()
	assert la.ok(), la.summary(context.temp_allocator)
}

fn test_array_slice_of_structs() {
	ps := [Point{x: 1, y: 2}, Point{x: 3, y: 4}, Point{x: 5, y: 6}]
	v :: ps.slice_view(1, 3)
	assert v[0].x == 3
	assert v[1].y == 6
	c := ps.slice_clone(0, 2)
	assert c[1].x == 3
	assert c.len == 2
	c.free()
	ps.free()
}
