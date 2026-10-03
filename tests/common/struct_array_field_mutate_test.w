struct Bag {
	items []int
}

struct Grid {
	cells [][]int
}

struct Inner {
	items []int
}

struct Outer {
	inner Inner
}

fn test_struct_array_field_mutate() {
	b := Bag{items: [1, 2]}
	b.items << 3
	b.items << 4
	assert b.items.len == 4
	assert b.items[3] == 4

	e := Bag{}
	e.items << 10
	e.items << 20
	assert e.items.len == 2
	assert e.items[0] == 10
	assert e.items[1] == 20

	h := &Bag{}
	h.items << 7
	assert h.items.len == 1
	assert h.items[0] == 7

	a := Bag{items: [1, 2, 3]}
	a.items[1] = 99
	assert a.items[0] == 1
	assert a.items[1] == 99

	g := Grid{cells: [[1], [2]]}
	g.cells[0] << 9
	assert g.cells[0].len == 2
	assert g.cells[0][1] == 9
	assert g.cells[1][0] == 2

	o := Outer{}
	o.inner.items << 5
	assert o.inner.items.len == 1
	assert o.inner.items[0] == 5
}
