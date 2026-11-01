enum Kind {
	a
	b
}

struct KindedPoint {
	x int
	k Kind = .b
}

g_points :: [2]KindedPoint{}

fn test_fixed_array_elements_get_field_defaults() {
	points := [3]KindedPoint{}
	assert points[2].k == .b
	assert points[2].x == 0
}

fn test_short_fixed_array_init_fills_with_field_defaults() {
	points := [3]KindedPoint{KindedPoint{x: 7}}
	assert points[0].x == 7
	assert points[0].k == .b
	assert points[2].k == .b
}

fn test_global_fixed_array_elements_get_field_defaults() {
	assert g_points[1].k == .b
}
