fn show(v $T) string {
	return '${v}'
}

fn apply(f fn (int) string, x int) string {
	return f(x)
}

fn apply_in_return(x int) string {
	return apply(fn(x int) string {
		return show(x)
	}, x)
}

fn test_anon_fn_param_in_poly_call() {
	s :: apply(fn(x int) string {
		return show(x)
	}, 3)
	assert s == '3'
	assert apply_in_return(4) == '4'
	t := ''
	t = apply(fn(x int) string {
		return show(x)
	}, 5)
	assert t == '5'
}

fn test_anon_fn_param_copy_str() {
	s :: apply(fn(x int) string {
		y :: x
		return '${y}'
	}, 6)
	assert s == '6'
}

fn test_anon_fn_poly_type_param() {
	ch := chan int{cap: 2}
	x :: fn(ch chan int) int {
		ch <- 1 or { return -1 }
		return 2
	}(ch)
	assert x == 2
	fn(ch chan int) {
		ch <- 3 or { return }
	}(ch)
	assert ch.len == 2
}
