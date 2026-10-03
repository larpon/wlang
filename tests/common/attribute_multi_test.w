@[params; other: 5]
struct Alpha {
	x int = 1
}

@[first; params; second: 'hello']
struct Beta {
	y int = 2
}

fn use_a(a Alpha) int {
	return a.x
}

fn use_b(b Beta) int {
	return b.y
}

fn test_attribute_multi() {
	assert use_a() == 1
	assert use_b() == 2
}
