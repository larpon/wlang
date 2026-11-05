fn find(ok bool) ?int {
	if ok {
		return 0
	}
	return none
}

fn test_if_unwrap_expr_value() {
	a :: if _ := find(true) { true } else { false }
	b :: if _ := find(false) { true } else { false }
	c :: if v := find(true) { v + 1 } else { -1 }
	assert a
	assert !b
	assert c == 1
	println('${a} ${b} ${c}')
}
