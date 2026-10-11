fibonacci_nested_if :: fn(x int) int {
	if x == 0 {
		return 0
	} else {
		if (x == 1) {
			return 1
		} else {
			return fibonacci_nested_if(x - 1) + fibonacci_nested_if(x - 2)
		}
	}
}

fibonacci_else_if :: fn(x int) int {
	if x == 0 {
		return 0
	} else if (x == 1) {
		return 1
	} else {
		return fibonacci_else_if(x - 1) + fibonacci_else_if(x - 2)
	}
}

fibonacci_trailing_return :: fn(x int) int {
	if x == 0 {
		return 0
	} else if (x == 1) {
		return 1
	}
	return fibonacci_trailing_return(x - 1) + fibonacci_trailing_return(x - 2)
}

recurse_to_zero :: fn(x int) int {
	if x <= 0 {
		return 0
	}
	return recurse_to_zero(x - 1) + recurse_to_zero(x - 2)
}

fn fib(n int) int {
	if n < 2 {
		return n
	}
	return fib(n - 2) + fib(n - 1)
}

fn fib_nested_if(n int) int {
	if n < 2 {
		if n == 0 {
			return 0
		} else if (n == 1) {
			return 1
		}
		return n
	}
	return fib_nested_if(n - 2) + fib_nested_if(n - 1)
}

fn test_recursive_fn_const() {
	assert fibonacci_nested_if(15) == 610
	assert fibonacci_else_if(15) == 610
	assert fibonacci_trailing_return(15) == 610
	assert recurse_to_zero(15) == 0
}

fn test_recursive_fn_decl() {
	assert fib(27) == 196418
	assert fib_nested_if(27) == 196418
}
