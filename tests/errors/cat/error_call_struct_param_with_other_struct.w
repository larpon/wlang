$import mem

@[params]
struct Opts {
	fail      bool
	allocator mem.Allocator
}

fn cpy(src string, o Opts) int {
	return if o.fail { 1 } else { 0 }
}

fn main() {
	al := mem.default_allocator()
	println(cpy('x', al))
}
