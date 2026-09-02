pub c_names :[3]string: ['a', 'b', 'c']

pub fn in_fixed_array_literal(k int) bool {
	return k in [3]int{1, 2, 3}
}

pub fn in_const_fixed_array(s string) bool {
	return s in c_names
}

pub fn in_array_literal(s string) bool {
	return s in ['x', 'y']
}

pub fn in_dynamic_array(s string) bool {
	a := ['x', 'y']
	r := s in a
	a.free()
	return r
}

pub fn in_map(k string) bool {
	m := #[string]int{}
	m['a'] = 1
	r := k in m
	m.free()
	return r
}

pub fn not_in_fixed_array_literal(k int) bool {
	return k !in [3]int{1, 2, 3}
}
