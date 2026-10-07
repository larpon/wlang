struct Thing {
	v int
}

fn (t &Thing) msg() string {
	return 'thing'
}

msg :: 'top level'

fn test_redeclaration_method_name() {
	t := Thing{v: 1}
	assert t.msg() == 'thing'
	assert msg == 'top level'
	e := error('boom')
	assert e.msg() == 'boom'
}
