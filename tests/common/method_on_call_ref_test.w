struct SumRef {
	sum int
}

fn (h &SumRef) doubled() int {
	return h.sum * 2
}

fn make_ref(nums []int) &SumRef {
	s := 0
	for n in nums {
		s += n
	}
	h := &SumRef{sum: s}
	return h
}

fn test_method_on_call_ref() {
	x := make_ref([1, 2, 3]).doubled()
	assert x == 12
	println(x)
	println(make_ref([10, 20, 30]).doubled())
}
