struct Point {
	x int
	y int
}

fn sum_field_sizes(v $T) int {
	total := 0
	$for field in $typeof(T).fields {
		total = total + field.type.size
	}
	return total
}

fn count_variants(v $T) int {
	n := 0
	$for variant in $typeof(T).variants {
		n = n + 1
	}
	return n
}

enum Color {
	red
	green
	blue
}

fn test_poly_fn_for_typeof() {
	p := Point{x: 1, y: 2}
	assert sum_field_sizes(p) == 8

	c := Color.red
	assert count_variants(c) == 3
}
