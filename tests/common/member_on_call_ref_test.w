struct SumRef {
	sum int
}

fn make_ref(nums []int) &SumRef {
	s := 0
	for n in nums {
		s += n
	}
	h := &SumRef{sum: s}
	return h
}

fn test_member_on_call_ref() {
	x := make_ref([1, 2, 3]).sum
	assert x == 6
	println(x)
	println(make_ref([10, 20, 30]).sum)
}
