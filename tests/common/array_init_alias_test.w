alias MyInt = int

struct Vec2 {
	x int
	y int
}

alias Position = Vec2

fn test_array_init_alias() {
	a :: []MyInt{len: 3, init: 5}
	assert a.len == 3
	assert a[0] == 5
	assert a[2] == 5
	ad :: []MyInt{len: 2}
	assert ad[0] == 0

	p :: []Position{len: 2, init: Position{x: 1, y: 2}}
	assert p[0].x == 1
	assert p[1].y == 2
	pd :: []Position{len: 1}
	assert pd[0].x == 0
}
