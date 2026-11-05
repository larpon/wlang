struct Pt {
	x int
	y int
}

fn test_map_of_structs_equality() {
	a :: #{'k': Pt{x: 1, y: 2}}
	b :: #{'k': Pt{x: 1, y: 2}}
	c :: #{'k': Pt{x: 9, y: 2}}
	assert a == b
	assert a != c
	assert #{'k': [1, 2]} == #{'k': [1, 2]}
	println('ok')
}
