struct Sock {
	fd int
}

fn main() {
	x := Sock{fd: 3}

	s := 'Sock{fd: ${x.fd}}'
	println(s)
	context.@allocator.free(s.str)

	println('fd is ${x.fd}'@temp)
	eprintln('e ${x.fd}'@temp)
	print('p ${x.fd}\n'@temp)
	println('ok')
}
