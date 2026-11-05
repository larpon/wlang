enum Kind {
	a
	b
}

struct Pt {
	x int
	y int
}

fn ret_if(k bool, n int) int {
	return if k {
		x :: n * 2
		x
	} else {
		y :: n + 1
		y
	}
}

fn ret_match(k Kind, n int) int {
	return match k {
		.a {
			x :: n * 3
			x
		}
		else {
			z :: n - 1
			z
		}
	}
}

fn ret_nested(k bool, n int) int {
	return if k {
		x :: n * 2
		if x > 4 {
			y :: x + 1
			y
		} else {
			-x
		}
	} else {
		1
	}
}

fn ret_elseif(n int) int {
	return if n < 0 {
		a :: -n
		a
	} else if n == 0 {
		b :: 100
		b
	} else {
		c :: n * 10
		c
	}
}

fn ret_struct(k bool, n int) Pt {
	return if k {
		x := n * 2
		Pt{x: x, y: x + 1}
	} else {
		Pt{x: 0, y: 0}
	}
}

fn ret_str(k bool) string {
	return if k {
		s :: 'yes'
		s
	} else {
		'no'
	}
}

fn decl_if(k bool, n int) int {
	v :: if k {
		x :: n * 2
		x
	} else {
		1
	}
	return v
}

fn test_if_expr_branch_locals() {
	assert ret_if(true, 3) == 6
	assert ret_if(false, 3) == 4
	assert ret_match(.a, 3) == 9
	assert ret_match(.b, 3) == 2
	assert ret_nested(true, 3) == 7
	assert ret_nested(true, 1) == -2
	assert ret_nested(false, 1) == 1
	assert ret_elseif(-5) == 5
	assert ret_elseif(0) == 100
	assert ret_elseif(4) == 40
	p :: ret_struct(true, 2)
	assert p.x == 4
	assert p.y == 5
	assert ret_str(true) == 'yes'
	assert ret_str(false) == 'no'
	assert decl_if(true, 4) == 8

	assert if true {
		q :: 1
		q
	} else {
		0
	} == 1

	println(if true {
		r :: 'hi'
		r
	} else {
		'bye'
	})
	println('ok')
}
