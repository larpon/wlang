struct ValueBuf.<$N int, $T> {
	data [N]T
	len  int
}

fn fixed_len.<$N int>(a [N]int) int {
	return N
}

fn fixed_sum.<$N int>(a [N]int, b [N]int) int {
	total := 0
	for i := 0; i < N; i++ {
		total += a[i] + b[i]
	}
	return total
}

fn buf_lens(a ValueBuf.<$N, $T>, b ValueBuf.<$N, $T>) int {
	return N + a.len + b.len
}

fn test_value_param_from_fixed_array_len() {
	assert fixed_len([3]int{}) == 3
	assert fixed_len([5]int{}) == 5
	assert fixed_len.<4>([4]int{}) == 4
	assert fixed_sum([2]int{1, 2}, [2]int{3, 4}) == 10
}

fn test_value_param_from_two_struct_instances() {
	x := ValueBuf.<3, int>{len: 1}
	y := ValueBuf.<3, int>{len: 2}
	assert buf_lens(x, y) == 6
}
