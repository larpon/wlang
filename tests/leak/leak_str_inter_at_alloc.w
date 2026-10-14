$import mem

struct Sock {
	fd int
}

pub fn (s Sock) str(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	return 'Sock{fd: ${s.fd}}'@(alloc)
}

fn main() {
	x := Sock{fd: 3}
	s := x.str(context.@allocator)
	println(s)
	context.@allocator.free(s.str)

	c := 'copy'@(context.@allocator)
	println(c)
	context.@allocator.free(c.str)

	arena := mem.make_arena(cap: 1024)
	al := arena.allocator()
	o := 'fd is ${x.fd}'@(al)
	println(o)
	arena.free()
	println('ok')
}
