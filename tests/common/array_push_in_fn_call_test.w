fn fill(nums &[]int) {
	nums << 42
}

fn test_array_push_in_fn_call() {
	nums := []int{}
	fill(&nums)
	assert nums.len == 1
	assert nums[0] == 42
	println('len=${nums.len} v=${nums[0]}')
	nums.free()
}
