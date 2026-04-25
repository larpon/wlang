struct Holder {
	sum int
}

fn (h Holder) doubled() int {
	return h.sum * 2
}

fn make_holder(nums []int) Holder {
	s := 0
	for n in nums {
		s += n
	}
	return Holder{sum: s}
}

fn main() {
	x := make_holder([1, 2, 3]).doubled()
	assert x == 12
	println(x)
	println(make_holder([10, 20, 30]).doubled())
}
