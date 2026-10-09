fn result_void_ref(x &int) !&void {
	return &x
}

fn option_void_ref(x &int) ?&void {
	return x
}

fn result_void_ref_nil() !&void {
	return nil
}

fn result_void_ref_of_void_ref() !&void {
	x :&void: nil
	return &x
}

fn test_return_ref_as_void_ref() {
	n := 5
	p := result_void_ref(&n) or { panic(err.msg()) }
	assert p != nil
	q := option_void_ref(&n) or { panic('none') }
	assert q == &n
	r := result_void_ref_nil() or { panic(err.msg()) }
	assert r == nil
	v := result_void_ref_of_void_ref() or { panic(err.msg()) }
	assert v != nil
}
