$test {
	w_flags: -no-bounds-checking
}

struct FixedArrayWithTail {
	f    [3]int
	tail int
}

fn fixed_at(s &FixedArrayWithTail, i int) int {
	return s.f[i]
}

fn fixed_ref_at(f &[3]int, i int) int {
	return f[i]
}

fn test_define_is_set() {
	$if @d.no_bounds_checking {
		assert true
	} $else {
		assert false
	}
}

fn test_array_index_past_len_is_not_checked() {
	a := [1, 2, 3]
	a.trim(1)
	assert a[2] == 3
	a.free()
}

fn test_fixed_array_index_past_len_is_not_checked() {
	s := FixedArrayWithTail{
		f:    [3]int{init: 7}
		tail: 42
	}
	assert fixed_at(&s, 3) == 42
	assert fixed_ref_at(&s.f, 3) == 42
}

fn next_index(calls &int) int {
	*calls += 1
	return 1
}

fn test_nested_array_index_is_evaluated_once() {
	calls := 0
	x := [[1, 2], [3, 4]]
	assert x[next_index(&calls)][0] == 3
	assert calls == 1
	x[1].free()
	x[0].free()
	x.free()
}
