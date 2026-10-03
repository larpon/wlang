struct Point {
	x int
	y int
}

fn test_map_str_array_value() {
	a := #{1: [10, 20], 2: [30]}
	println(a.str())

	c := #{1: #{2: 3}, 4: #{5: 6}}
	println(c.str())

	e := #{1: [[3], [4, 5]]}
	println(e.str())

	p := &Point{x: 1, y: 2}
	f := #{7: p}
	println(f.str())

	g := #{1: [Point{x: 1, y: 2}]}
	println(g.str())
}
