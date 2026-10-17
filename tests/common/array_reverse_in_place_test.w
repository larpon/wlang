struct Point {
	x int
	y f64
}

fn test_array_reverse_in_place() {
	a := [1, 2, 3, 4, 5]
	a.reverse_in_place()
	assert a == [5, 4, 3, 2, 1]
	b := [1, 2, 3, 4]
	b.reverse_in_place()
	assert b == [4, 3, 2, 1]
}

fn test_array_reverse_in_place_empty_and_single() {
	a := []int{}
	a.reverse_in_place()
	assert a.len == 0
	b := [7]
	b.reverse_in_place()
	assert b == [7]
}

fn test_array_reverse_in_place_of_strings_and_structs() {
	s := ['a', 'bc', 'def']
	s.reverse_in_place()
	assert s == ['def', 'bc', 'a']
	p := [Point{x: 1, y: 1.5}, Point{x: 2, y: 2.5}, Point{x: 3, y: 3.5}]
	p.reverse_in_place()
	assert p == [Point{x: 3, y: 3.5}, Point{x: 2, y: 2.5}, Point{x: 1, y: 1.5}]
	u := [u8(1), 2, 3]
	u.reverse_in_place()
	assert u == [u8(3), 2, 1]
}
