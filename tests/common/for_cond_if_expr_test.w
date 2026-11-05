fn test_for_cond_if_expr() {
	n := 0
	for if n < 3 { n < 3 } else { false } {
		n++
	}
	assert n == 3
}

fn test_for_cond_if_expr_with_stmts() {
	n := 0
	for if n < 6 {
		z :: n
		z < 6
	} else {
		false
	} {
		n++
	}
	assert n == 6
}

fn test_for_cond_if_else_if_expr() {
	n := 0
	for if n < 2 { true } else if n < 4 { n != 3 } else { false } {
		n++
	}
	assert n == 3
}

fn test_for_cond_match_expr() {
	n := 0
	for match n {
		0, 1 { true }
		else { false }
	} {
		n++
	}
	assert n == 2
}
