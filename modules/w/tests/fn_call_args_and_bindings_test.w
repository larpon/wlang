global_num := 10

sum :: fn(a int, b int) int {
	c := a + b
	return c
}

$code 'sum_semicolon :: fn(a int, b int) int { c := a + b; return c; }'

$code 'sum_no_separator :: fn(a int, b int) int {
  c := a + b return c
}'

sum_global :: fn(a int, b int) int {
	c := a + b
	return c + global_num
}

outer_void :: fn() {
	sum(1, 2) + sum(3, 4)
}

$code 'outer_void_semicolon :: fn() { sum_semicolon(1, 2) + sum_semicolon(3, 4); }'

outer :: fn() int {
	return sum(1, 2) + sum(3, 4)
}

$code 'outer_semicolon :: fn() int { return sum_semicolon(1, 2) + sum_semicolon(3, 4); }'

outer_global :: fn() int {
	return sum_global(1, 2) + sum_global(3, 4) + global_num
}

fn test_fn_call() {
	assert sum(1, 2) == 3
	assert sum_semicolon(1, 2) == 3
	assert sum_no_separator(1, 2) == 3
}

fn test_fn_calls_in_expression() {
	assert sum(1, 2) + sum(3, 4) == 10
	assert sum_semicolon(1, 2) + sum_semicolon(3, 4) == 10
}

fn test_void_fn_calling_fns() {
	outer_void()
	outer_void_semicolon()
}

fn test_fn_calling_fns() {
	assert outer() == 10
	assert outer_semicolon() == 10
}

fn test_fns_reading_global() {
	assert outer_global() + global_num == 50
}
