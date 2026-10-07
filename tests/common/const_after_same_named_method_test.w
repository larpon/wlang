struct Thing {
	v int
}

fn (t &Thing) msg() string {
	return 'thing'
}

msg :: 'top level'

fn test_const_after_same_named_method() {
	assert msg == 'top level'
}
