struct Point {
	x int
	y int
}

fn main() {
	p := Point{x: 1, y: 2}
	$for f in $typeof(Point).fields {
		p.$(f.name) = p.$(f.name) * 10
	}
	assert p.x == 10
	assert p.y == 20
	println('${p.x} ${p.y}')
}
