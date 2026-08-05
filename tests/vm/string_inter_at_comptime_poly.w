struct Aa {
	x int
}

struct Bb {
	x int
	y int
}

fn show(v $T) {
	$for f in $typeof(T).fields {
		println('field ${f.name}'@comptime)
	}
}

fn main() {
	show(Aa{x: 1})
	show(Bb{x: 1, y: 2})
}
