struct Holder {
	sum int
}

fn (h &Holder) doubled() int {
	return h.sum * 2
}

fn make_ref(nums []int) &Holder {
	s := 0
	for n in nums {
		s += n
	}
	h := &Holder{sum: s}
	return h
}

fn main() {
	x := make_ref([1, 2, 3]).doubled()
	assert x == 12
	println(x)
	println(make_ref([10, 20, 30]).doubled())
}
