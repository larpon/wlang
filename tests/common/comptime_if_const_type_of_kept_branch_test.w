struct Small {
	a int
}

struct Big {
	a int
	b i64
}

fn test_fixed_arrays_of_different_sizes() {
	names :: $if false { [1]string{'a'} } $else { [2]string{'a', 'b'} }
	assert names.len == 2
	assert names[1] == 'b'
}

fn test_different_structs() {
	v :: $if false { Small{a: 1} } $else { Big{a: 1, b: 2} }
	assert v.b == 2
	assert $typeof(v).name == 'Big'
}

fn test_fns_with_different_signatures() {
	pick :: $if false {
		fn(a int) int {
			return a
		}
	} $else {
		fn() int {
			return 7
		}
	}
	assert pick() == 7
}

fn test_value_or_fn() {
	x :: $if false { 100 } $else {
		fn() int {
			return 1
		}
	}
	assert x() == 1
}
