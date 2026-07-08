$import mem

fn main() {
	al := mem.default_allocator()
	i := 0
	for i < 3000 {
		ints := #{1: 10, 2: 20, 3: 30}
		s1 := ints.str()
		al.free(s1.str)
		ints.free()

		strs := #{'a': 1, 'b': 2}
		s2 := strs.str()
		al.free(s2.str)
		strs.free()

		vals := #{1: 'x', 2: 'y'}
		s3 := vals.str()
		al.free(s3.str)
		vals.free()

		i = i + 1
	}
	println('ok')
}
