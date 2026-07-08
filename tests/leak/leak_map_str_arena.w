$import mem

fn main() {
	arena := mem.make_arena(1024 * 1024)
	al := arena.allocator()
	acc := 0
	push_context {
		context.@allocator = al
		i := 0
		for i < 3000 {
			ints := #{1: 10, 2: 20, 3: 30}
			acc = acc + int(ints.str().len)
			strs := #{'a': 1, 'b': 2}
			acc = acc + int(strs.str().len)
			vals := #{1: 'x', 2: 'y'}
			acc = acc + int(vals.str().len)
			arena.reset()
			i = i + 1
		}
	}
	arena.free()
	assert acc > 0
	println('ok')
}
