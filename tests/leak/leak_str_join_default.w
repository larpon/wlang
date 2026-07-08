$import mem

fn main() {
	al := mem.default_allocator()
	a := 'foo'
	b := 'bar'
	i := 0
	for i < 5000 {
		s := '${a}${b}${a}'
		al.free(s.str)
		j := join(a, b, a, al)
		al.free(j.str)
		i = i + 1
	}
	println('ok')
}
