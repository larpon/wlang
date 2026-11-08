c_names :: [3]string{'a', 'bb', 'ccc'}

struct Pt {
	x int
}

fn pick(items &string, i int) string {
	return items[i]
}

fn test_pointer_index_of_non_byte_type() {
	assert pick(&c_names[0], 2) == 'ccc'
	ints := [10, 20, 30]
	ip := &int(ints.data)
	assert ip[2] == 30
	points := [Pt{x: 1}, Pt{x: 2}]
	pp := &Pt(points.data)
	assert pp[1].x == 2
	// single reference to array indexes the array
	ints_ref := &ints
	assert ints_ref[1] == 20
	s := 'hey'
	assert s[1] == u8(`e`)
	sp := &s
	assert sp[0] == 'hey'
}
