@[params]
struct Config {
	base int
	mult int = 1
}

fn g(parts ...int, config Config) int {
	s := config.base
	for p in parts {
		s = s + p * config.mult
	}
	return s
}

fn test_variadic_fn_params_struct() {
	assert g(1, 2, 3, base: 100, mult: 2) == 112
	assert g(1, 2, 3) == 6
	assert g(base: 50) == 50
	assert g() == 0
	println('ok')
}
