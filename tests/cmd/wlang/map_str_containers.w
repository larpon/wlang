struct Point {
	x int
	y int
}

fn main() {
	a := #{1: [10, 20], 2: [30]}
	println(a.str())

	b := #{'a': [1, 2], 'b': [3]}
	println(b.str())

	c := #{1: #{2: 3}, 4: #{5: 6}}
	println(c.str())

	d := #{1: #{2: [3]}}
	println(d.str())

	e := #{1: [[3], [4, 5]]}
	println(e.str())

	p := &Point{x: 1, y: 2}
	f := #{7: p}
	println(f.str())

	g := #{1: [Point{x: 1, y: 2}]}
	println(g.str())

	println('a is ${a.str()}')
}
