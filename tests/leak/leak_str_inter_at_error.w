fn fails(i int) ! {
	return error('boom ${i}!'@error)
}

fn main() {
	acc := 0
	i := 0
	for i < 100 {
		fails(i) or { acc = acc + int(err.msg().len) }
		i = i + 1
	}
	assert acc > 0
	println('ok')
}
