struct Point {
	x int
	y int
}

fn main() {
	p := Point{x: 1, y: 2}
	sum := 0
	$for f in $typeof(Point).fields {
		sum = sum + p.$(f.name)
	}
	assert sum == 3
	println('${sum}')
}
