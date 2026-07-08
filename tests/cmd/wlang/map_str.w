struct Point {
	x int
	y int
}

enum Color {
	red
	green
	blue
}

fn main() {
	a := #{1: 10, 2: 20, 3: 30}
	println(a.str())

	b := #{'one': 1, 'two': 2}
	println(b.str())

	c := #{1: 'x', 2: 'y'}
	println(c.str())

	d := #{'k': 'v'}
	println(d.str())

	e := #{42: 100}
	println(e.str())

	println('map a is ${a}')
	println('and d is ${d.str()}')

	a[4] = 40
	a.delete(2)
	println(a.str())

	pts := #{1: Point{x: 1, y: 2}}
	println(pts.str())

	cols := #{1: Color.red, 2: Color.blue}
	println(cols.str())
}
