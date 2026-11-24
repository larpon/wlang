fn reassign_array(a &[]u64) {
	*a = []u64{len: 5}
}

fn reassign_map(m &#[string]int) {
	*m = #{
		'x': 1
		'y': 2
	}
}

fn reassign_variadic(a ...int) int {
	a = [9]
	return a.len
}

fn test_array_param_reassign_reaches_caller() {
	a := [u64(1), 2]
	reassign_array(&a)
	assert a.len == 5
	assert a[0] == 0
}

fn test_map_param_reassign_reaches_caller() {
	m := #[string]int{}
	reassign_map(&m)
	assert m.len == 2
	assert m['y'] == 2
}

fn test_variadic_param_reassign_stays_local() {
	assert reassign_variadic(1, 2, 3) == 1
}
