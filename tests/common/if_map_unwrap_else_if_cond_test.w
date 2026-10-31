fn branch_of(m #[string]int, key string, arr []int, needle int) string {
	if v := m[key] {
		return 'found ${v}'
	} else if needle in arr {
		return 'in'
	} else if m['b'] > 0 {
		return 'b ${m['b']}'
	} else {
		return 'else'
	}
}

fn test_if_map_unwrap_else_if_cond() {
	m := #{'a': 1}
	arr := [1, 2]
	assert branch_of(m, 'a', arr, 2) == 'found 1'
	assert branch_of(m, 'x', arr, 2) == 'in'
	assert branch_of(m, 'x', arr, 7) == 'else'
	m2 := #{'b': 5}
	assert branch_of(m2, 'x', arr, 7) == 'b 5'
}
