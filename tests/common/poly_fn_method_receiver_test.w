struct Vec2 {
	x int
	y int
}

fn (v $T) coords_sum() int {
	return v.x + v.y
}

fn (v $T) scaled(n $T) $T {
	return n
}

fn test_poly_fn_method_receiver() {
	v := Vec2{x: 3, y: 4}
	assert v.coords_sum() == 7
	w := Vec2{x: 1, y: 2}
	assert v.scaled(w).y == 2
}
