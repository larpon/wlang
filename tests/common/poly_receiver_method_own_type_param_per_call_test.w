struct Picker {
	seed int
}

fn (p &$T) first(items []$U) $U {
	return items[0]
}

fn test_own_type_param_binds_per_call() {
	p := Picker{}
	assert p.first([3, 4]) == 3
	assert p.first(['a', 'b']) == 'a'
	assert p.first([2.5]) == 2.5
}
