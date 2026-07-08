$import mem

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
	al := mem.default_allocator()
	i := 0
	for i < 3000 {
		ints := #{1: 10, 2: 20, 3: 30}
		s1 := ints.str()
		al.free(s1.str)
		ints.free()

		strs := #{'a': 1, 'b': 2}
		s2 := strs.str()
		al.free(s2.str)
		strs.free()

		vals := #{1: 'x', 2: 'y'}
		s3 := vals.str()
		al.free(s3.str)
		vals.free()

		pts := #{1: Point{x: i, y: i + 1}, 2: Point{x: 0, y: 0}}
		s4 := pts.str()
		al.free(s4.str)
		pts.free()

		cols := #{1: Color.red, 2: Color.blue}
		s5 := cols.str()
		al.free(s5.str)
		cols.free()

		i = i + 1
	}
	println('ok')
}
