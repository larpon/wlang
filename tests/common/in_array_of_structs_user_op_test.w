struct Od {
	v int
}

fn (a &Od) == (b &Od) bool {
	return a.v % 2 == b.v % 2
}

fn test_in_array_of_structs_user_op() {
	assert Od{v: 2} in [Od{v: 4}]
	assert Od{v: 1} !in [Od{v: 4}]

	o := []Od{}
	o << Od{v: 4}
	assert Od{v: 2} in o
	assert Od{v: 1} !in o

	println('ok')
}
