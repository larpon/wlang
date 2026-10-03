struct SumValue {
	sum int
}

fn (h SumValue) doubled() int {
	return h.sum * 2
}

fn make_sum_value(nums []int) SumValue {
	s := 0
	for n in nums {
		s += n
	}
	return SumValue{sum: s}
}

fn test_method_on_call() {
	x := make_sum_value([1, 2, 3]).doubled()
	assert x == 12
	println(x)
	println(make_sum_value([10, 20, 30]).doubled())
}
