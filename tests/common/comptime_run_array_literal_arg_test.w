$import './test_modules/runarrayargmod' as runarrayargmod

struct RunPoint {
	x int
	y int
}

fn sum(xs []int) int {
	total := 0
	for _, x in xs {
		total += x
	}
	return total
}

fn sum_points(points []RunPoint) int {
	return points[0].x + points[1].y
}

sum_const :: $run sum([1, 2, 3])
points_const :: $run sum_points([RunPoint{x: 1}, RunPoint{y: 5}])

fn test_run_array_literal_arg() {
	assert sum_const == 6
	assert points_const == 6
	local_sum :: $run sum([4, 5])
	assert local_sum == 9
}

fn test_run_array_literal_arg_of_module_const() {
	assert runarrayargmod.sum_const == 15
}
