fn main() {
	acc := 0
	i := 0
	for i < 100 {
		s :: 'tmp ${i}!'@temp
		acc = acc + int(s.len)
		i = i + 1
	}
	assert acc > 0
	println('ok')
}
