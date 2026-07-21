struct Point {
	x int
	y int
}

fn dump(v $T) {
	$for field in $typeof(T).fields {
		println('${field.name}: ${field.type.name}')
	}
}

p := Point{x: 1, y: 2}
dump(p)
