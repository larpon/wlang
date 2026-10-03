fn test_if_expr_nested_in_branches() {
	a := if true {
		if false {
			1
		} else {
			2
		}
	} else {
		if true {
			3
		} else {
			4
		}
	}
	assert a == 2

	b := if false {
		if false {
			1
		} else {
			2
		}
	} else {
		if true {
			3
		} else {
			4
		}
	}
	assert b == 3

	c := if true {
		if true {
			if false {
				10
			} else {
				20
			}
		} else {
			30
		}
	} else {
		40
	}
	assert c == 20

	d := if false {
		99
	} else if true {
		if true {
			7
		} else {
			8
		}
	} else {
		0
	}
	assert d == 7

	e := if true { 10 } else { 20 }
	f := if false { 30 } else { 40 }
	assert e == 10
	assert f == 40
}
