enum Kind {
	a
	b
	c
}

struct Pt {
	x int
	y int
}

fn nested_in_match(k Kind, n int) int {
	return match k {
		.a {
			if n <= 0 {
				0
			} else {
				2
			}
		}
		.b {
			if n < 0 {
				-1
			} else if n == 0 {
				10
			} else {
				20
			}
		}
		else {
			1
		}
	}
}

fn nested_in_if(k bool, n int) int {
	return if k {
		if n * 2 > 4 {
			n * 2
		} else {
			-(n * 2)
		}
	} else {
		1
	}
}

fn deep(n int) int {
	return if n > 0 {
		if n > 10 {
			if n > 100 {
				3
			} else {
				2
			}
		} else {
			1
		}
	} else {
		0
	}
}

fn match_in_if(k Kind, b bool) int {
	return if b {
		match k {
			.a { 100 }
			.b { 200 }
			else { 300 }
		}
	} else {
		0
	}
}

fn aggregate_arm(b bool) Pt {
	return if b {
		if b {
			Pt{x: 1, y: 2}
		} else {
			Pt{x: 3, y: 4}
		}
	} else {
		Pt{x: 5, y: 6}
	}
}

fn str_arm(b bool) string {
	return if b {
		if b {
			'yes'
		} else {
			'no'
		}
	} else {
		'none'
	}
}

fn stmt_if_stays_neutral(n int) int {
	i := 0
	if n > 0 {
		i = 1
		if n > 1 {
			i = 2
		}
	}
	return i
}

fn test_if_expr_as_branch_value() {
	assert nested_in_match(.a, 0) == 0
	assert nested_in_match(.a, 5) == 2
	assert nested_in_match(.b, -3) == -1
	assert nested_in_match(.b, 0) == 10
	assert nested_in_match(.b, 7) == 20
	assert nested_in_match(.c, 0) == 1

	assert nested_in_if(true, 3) == 6
	assert nested_in_if(true, 1) == -2
	assert nested_in_if(false, 3) == 1

	assert deep(-1) == 0
	assert deep(5) == 1
	assert deep(50) == 2
	assert deep(500) == 3

	assert match_in_if(.a, true) == 100
	assert match_in_if(.b, true) == 200
	assert match_in_if(.c, true) == 300
	assert match_in_if(.a, false) == 0

	p := aggregate_arm(true)
	assert p.x == 1
	assert p.y == 2
	q := aggregate_arm(false)
	assert q.x == 5
	assert q.y == 6

	assert str_arm(true) == 'yes'
	assert str_arm(false) == 'none'

	assert stmt_if_stays_neutral(0) == 0
	assert stmt_if_stays_neutral(1) == 1
	assert stmt_if_stays_neutral(2) == 2

	println('ok')
}
