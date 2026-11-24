$if 320 > 1500 {
	$error('never happens')
}

struct P3 {
	x f32
	y f32
	z f32
}

fn fill(pts &[]P3) {
	pts << P3{x: 1.0, y: 2.0, z: 3.0}
	pts << P3{
		x: 4.0
		y: 5.0
		z: 6.0
	}
}

fn fill_ints(nums &[]int) {
	nums << 42
}

fn test_compile_time_if_with_array_push_in_fn() {
	pts := []P3{}
	fill(&pts)
	assert pts.len == 2
	assert pts[1].x == 4.0
	nums := []int{}
	fill_ints(&nums)
	assert nums.len == 1
	assert nums[0] == 42
	nums.free()
	pts.free()
}
