struct Box {
	items []int
}

fn pick(flag bool) []int {
	a :: if flag {
		[1, 2, 3]
	} else {
		[4, 5]
	}
	return a
}

fn chain(n int) []int {
	a :: if n == 0 {
		[0]
	} else if n == 1 {
		[1, 1]
	} else {
		[2, 2, 2, 2]
	}
	return a
}

fn take(xs []int) int {
	return xs.len
}

fn test_array_init_in_if_expression() {
	x := pick(true)
	assert x.len == 3
	assert x[2] == 3
	x.free()

	y := pick(false)
	assert y.len == 2
	assert y[0] == 4
	y.free()

	c0 := chain(0)
	assert c0.len == 1
	c0.free()

	c1 := chain(1)
	assert c1.len == 2
	c1.free()

	c2 := chain(2)
	assert c2.len == 4
	c2.free()

	f := true
	b := Box{
		items: if f {
			[1, 2, 3]
		} else {
			[9]
		}
	}
	assert b.items.len == 3
	b.items.free()

	assert take(if f {
		[1, 2]
	} else {
		[3, 4, 5]
	}) == 2

	nested := if f {
		if f {
			[7, 7]
		} else {
			[8]
		}
	} else {
		[0]
	}
	assert nested.len == 2
	assert nested[1] == 7
	nested.free()

	strs := if f {
		['a', 'b']
	} else {
		['c']
	}
	assert strs.len == 2
	strs.free()
}
