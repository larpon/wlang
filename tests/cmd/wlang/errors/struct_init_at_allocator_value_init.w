$import mem

struct Point {
	x int
}

fn main() {
	a := mem.default_allocator()
	p := Point{x: 1, @allocator: a}
	println(p.x.str())
}
