struct SumResult {
	sum int
}

fn make_sum_result(nums []int) SumResult {
	s := 0
	for n in nums {
		s += n
	}
	return SumResult{sum: s}
}

fn main() {
	x := make_sum_result([1, 2, 3]).sum
	assert x == 6
	println(x)
	println(make_sum_result([10, 20, 30]).sum)
}
