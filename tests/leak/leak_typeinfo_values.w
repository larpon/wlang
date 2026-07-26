struct Point {
	x int
	y int
}

fn probe(v $T) string {
	ti := $typeof(T)
	return ti.name
}

fn main() {
	i := 0
	for i < 3000 {
		n := probe(i)
		s := probe('x')
		p := probe(Point{x: i, y: 2})
		if n.len + s.len + p.len == 0 {
			panic('bad')
		}
		i = i + 1
	}
	println('ok')
}
