$test {
	w_flags: -cc gcc
}

struct IntArrayBag {
	arr []int
}

fn make_int_array_bag() IntArrayBag {
	return IntArrayBag{
		arr: [7, 8]
	}
}

fn test_index_of_call_result_member() {
	bag := make_int_array_bag()
	assert make_int_array_bag().arr[1] == 8
	assert bag.arr[0] == 7
}
