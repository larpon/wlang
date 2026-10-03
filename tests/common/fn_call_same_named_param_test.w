fn count(count int) int {
	return count + 1
}

fn test_fn_call_same_named_param() {
	assert count(3) == 4
}
