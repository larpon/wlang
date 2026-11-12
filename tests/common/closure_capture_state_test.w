struct Counter {
	n    int
	name string
}

fn new_counter(start int) fn () int {
	return fn [start]() int {
		start++
		return start
	}
}

fn new_named(c Counter) fn (string) string {
	return fn [c](suffix string) string {
		c.n++
		c.name = '${c.name}${suffix}'
		return '${c.name}:${c.n}'
	}
}

fn new_reset(c Counter) fn (bool) int {
	return fn [c](reset bool) int {
		if reset {
			c = Counter{
				n: 100
			}
		}
		c.n++
		return c.n
	}
}

fn test_scalar_state() {
	next := new_counter(0)
	next()
	next()
	assert next() == 3
	other := new_counter(10)
	assert other() == 11
	assert next() == 4
}

fn test_outer_variable_is_not_changed() {
	n := 1
	f := fn [n]() int {
		n += 10
		return n
	}
	f()
	assert f() == 21
	assert n == 1
}

fn test_struct_field_state() {
	c := Counter{
		name: 'a'
	}
	f := new_named(c)
	f('b')
	assert f('c') == 'abc:2'
	assert c.n == 0
	assert c.name == 'a'
}

fn test_struct_assign_state() {
	f := new_reset(Counter{})
	f(false)
	assert f(false) == 2
	assert f(true) == 101
	assert f(false) == 102
}

fn test_nested_closure_copies_current_state() {
	n := 1
	outer := fn [n]() fn () int {
		n *= 2
		return fn [n]() int {
			return n
		}
	}
	first := outer()
	second := outer()
	assert first() == 2
	assert second() == 4
}

fn test_array_copy_shares_its_elements() {
	arr := [1, 2]
	f := fn [arr]() int {
		arr[0]++
		return arr[0]
	}
	f()
	assert f() == 3
	assert arr[0] == 3
	arr.free()
}
