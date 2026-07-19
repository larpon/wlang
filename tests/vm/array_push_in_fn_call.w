fn fill(nums []int) {
	nums << 42
}

fn main() {
	nums := []int{}
	fill(nums)
	assert nums.len == 1
	assert nums[0] == 42
	println('len=${nums.len} v=${nums[0]}')
	nums.free()
}
