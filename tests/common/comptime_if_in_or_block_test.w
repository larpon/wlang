fn might_fail(ok bool) !int {
	if !ok {
		return error('nope')
	}
	return 1
}

fn test_comptime_if_in_or_block() {
	v := might_fail(false) or {
		$if @d.trace_or_block {
			assert err.msg() == 'nope'
		} $else {
			assert err.msg().len == 4
		}
		0
	}
	assert v == 0

	m := #[string]int{}
	m['a'] = 1
	i := m['b'] or {
		$if @d.trace_or_block {
			assert m.len == 1
		}
		3
	}
	assert i == 3
	m.free()
}
