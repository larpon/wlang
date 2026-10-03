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

fn test_string_inter_at_comptime_poly() {
	show(Aa{x: 1})
	show(Bb{x: 1, y: 2})
}
