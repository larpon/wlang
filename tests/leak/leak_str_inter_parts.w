struct Sock {
	fd int
}

fn main() {
	x := Sock{fd: 3}

	s := 'Sock{fd: ${x.fd}}'
	println(s)
	context.@allocator.free(s.str)

	f := '${x.fd:5d}|${x.fd:x}|${x.fd:.2f}'
	println(f)
	context.@allocator.free(f.str)

	r := 'r=${`a`}!'
	println(r)
	context.@allocator.free(r.str)

	only := '${x.fd}'
	println(only)
	context.@allocator.free(only.str)

	p := '>${x.fd:8}<'
	println(p)
	context.@allocator.free(p.str)
	println('ok')
}
