struct Vec {
	x int
	y int
}

fn (a &Vec) == (b &Vec) bool {
	return a.x == b.x && a.y == b.y
}

fn (a &Vec) != (b &Vec) bool {
	return a.x != b.x || a.y != b.y
}

fn (a &Vec) < (b &Vec) bool {
	return a.x * a.x + a.y * a.y < b.x * b.x + b.y * b.y
}

fn (a &Vec) <= (b &Vec) bool {
	return a.x * a.x + a.y * a.y <= b.x * b.x + b.y * b.y
}

fn (a &Vec) > (b &Vec) bool {
	return a.x * a.x + a.y * a.y > b.x * b.x + b.y * b.y
}

fn (a &Vec) >= (b &Vec) bool {
	return a.x * a.x + a.y * a.y >= b.x * b.x + b.y * b.y
}

fn test_operator_method_all_ops() {
	v1 :: &Vec{x: 1, y: 2}
	v2 :: &Vec{x: 3, y: 4}
	assert v1.x < v2.x
	println('${v1.x} ${v2.y}')
}
