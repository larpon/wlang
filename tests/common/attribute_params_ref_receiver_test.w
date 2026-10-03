@[params]
struct Opts {
	size int = 64
	flag bool = true
}

// NOTE: A `@[params]` struct must not, normally, be *passed* by reference, but it is allowed in method receivers
fn (o &Opts) sized() int {
	if o.size < 8 {
		return 8
	}
	return o.size
}

fn take(name string, o Opts) int {
	return o.sized()
}

fn test_attribute_params_ref_receiver() {
	assert take('a', size: 4) == 8
	assert take('b', size: 100) == 100
	assert take('c') == 64
	d := Opts{}
	assert d.sized() == 64
	println('ok')
}
