struct Pt {
	x int
	y f64
}

fn sum_with(n int) int {
	total := n
	add := fn [&total](y int) {
		total += y
	}
	add(2)
	add(3)
	return total
}

fn bump_param(n int) int {
	inc := fn [&n]() {
		n++
	}
	inc()
	inc()
	return n
}

fn test_scalar_written_by_the_closure() {
	x := 1
	f := fn [&x](y int) {
		x += y
	}
	f(2)
	f(3)
	assert x == 6
	assert sum_with(10) == 15
	assert bump_param(5) == 7
}

fn test_closure_sees_later_writes() {
	x := 1
	get := fn [&x]() int {
		return x
	}
	assert get() == 1
	x = 100
	assert get() == 100
}

fn test_struct_and_array() {
	p := Pt{x: 1, y: 0.5}
	move := fn [&p](d int) {
		p.x += d
		p.y *= 2.0
	}
	move(4)
	assert p.x == 5
	assert p.y == 1.0
	a := []int{}
	push := fn [&a](v int) {
		a << v
	}
	push(1)
	push(2)
	assert a.len == 2
	assert a[1] == 2
}

fn test_string() {
	s := 'a'
	f := fn [&s]() {
		s = 'b'
	}
	f()
	assert s == 'b'
}

fn test_mixed_with_value_captures() {
	count := 0
	step := 3
	f := fn [&count, step]() {
		count += step
		step = 0
	}
	f()
	f()
	assert count == 3
	assert step == 3
}

fn test_shared_by_two_closures() {
	x := 0
	inc := fn [&x]() {
		x++
	}
	get := fn [&x]() int {
		return x
	}
	inc()
	inc()
	assert get() == 2
}

fn test_nested() {
	c := 0
	outer := fn [&c]() {
		inner := fn [&c]() {
			c += 10
		}
		inner()
		c += 1
		// value capture copy value
		copy := fn [c]() int {
			return c
		}
		c += 100
		assert copy() == c - 100
	}
	outer()
	outer()
	assert c == 222
}
