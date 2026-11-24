struct Box {
	saved []int
	h     int
}

struct Item {
	x int
}

fn (b &Box) grab() {
	b.h = b.saved.pop()
}

fn take(v int) int {
	return v
}

fn ret_pop(a &[]int) int {
	return a.pop()
}

fn ret_pop_local(a &[]int) int {
	x :: a.pop()
	return x
}

fn ret_pop_item(a &[]Item) Item {
	return a.pop()
}

fn test_array_pop_as_value() {
	a := []int{cap: 8}
	a << 7
	x :: a.pop()
	assert x == 7

	y := 0
	a << 1
	y = a.pop()
	assert y == 1

	b := &Box{
		saved: []int{cap: 4}
		h:     -1
	}
	b.saved << 9
	b.h = b.saved.pop()
	assert b.h == 9
	b.saved << 11
	b.grab()
	assert b.h == 11

	c := Box{
		saved: []int{cap: 4}
		h:     -1
	}
	c.saved << 13
	c.h = c.saved.pop()
	assert c.h == 13

	a << 2
	assert take(a.pop()) == 2
	a << 3
	assert a.pop() + 100 == 103
	a << 4
	assert a.pop() == 4
	a << 5
	println(a.pop())

	dst := [0, 0, 0]
	src := [1, 2, 3]
	dst[0] = src.pop()
	assert dst[0] == 3

	items := []Item{cap: 2}
	items << Item{x: 42}
	it := Item{x: 0}
	it = items.pop()
	assert it.x == 42

	n := [5, 4, 3, 2, 1]
	sum := 0
	for n.len > 0 {
		sum = sum + n.pop()
	}
	assert sum == 15

	d := [1, 2]
	d.pop()
	assert d.len == 1

	r := []int{cap: 4}
	r << 21
	assert ret_pop(&r) == 21
	r << 22
	assert ret_pop_local(&r) == 22

	ri := []Item{cap: 2}
	ri << Item{x: 23}
	assert ret_pop_item(&ri).x == 23
}
