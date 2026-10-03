struct Attribute {
	ident string
}

fn (a [4]Attribute) has(ident string) bool {
	for _, attribute in a {
		if attribute.ident == ident {
			return true
		}
	}
	return false
}

fn (a [4]Attribute) idents() int {
	n := 0
	for i, attribute in a {
		if attribute.ident != '' {
			n = n + i
		}
	}
	return n
}

fn test_fixed_array_method_for_in_receiver() {
	a := [4]Attribute{}
	a[0] = Attribute{ident: 'params'}
	a[2] = Attribute{ident: 'shadow'}
	assert a.has('params')
	assert a.has('shadow')
	assert !a.has('foreign')
	assert a.idents() == 2
	println('ok')
}
