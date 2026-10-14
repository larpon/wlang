$import mem

fn main() {
	arena := mem.make_arena(cap: 1024 * 1024) // 1 MiB block
	al := arena.allocator()
	a := 'foo'
	b := 'bar'
	acc := 0
	push_context {
		context.@allocator = al
		i := 0
		for i < 5000 {
			s := '${a}-${b}-${i}'
			acc = acc + int(s.len)
			j := join(a, b, al)
			acc = acc + int(j.len)
			arena.reset()
			i = i + 1
		}
	}
	arena.free()
	assert acc > 0
	println('ok')
}
