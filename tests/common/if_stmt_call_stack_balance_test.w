// Tests that function calls as the last statement in if-blocks don't leak
// return values onto the stack, and that if-expressions still produce values.

fn returns_int() int {
	return 42
}

fn side_effect() bool {
	return true
}

fn test_if_stmt_call_stack_balance() {
	x :: 0

	// if-statement: call return value must be discarded
	if x == 0 {
		side_effect()
	}

	a :: 1 + 2
	assert a == 3

	// Multiple if-statements with calls
	if true {
		returns_int()
	}
	if true {
		side_effect()
	}

	b :: 10 + 20
	assert b == 30

	// Nested if with call in inner block
	if true {
		if true {
			returns_int()
		}
	}

	c :: 5 * 5
	assert c == 25

	// if-else with calls in both branches
	if false {
		returns_int()
	} else {
		side_effect()
	}

	d :: 100
	assert d == 100

	// if-expression: value must be preserved
	e :: if true { 10 } else { 20 }
	assert e == 10

	f :: if false { 10 } else { 20 }
	assert f == 20

	g :: if x == 0 { returns_int() } else { 0 }
	assert g == 42
}
