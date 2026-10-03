struct Thing {
	v int
}

fn (t &Thing) msg() string {
	return 'thing'
}

msg :: 'top level'

fn main() {
	t := Thing{v: 1}
	println(t.msg())
	println(msg)
	e := error('boom')
	println(e.msg())
}
