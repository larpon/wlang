fn use_allocator() int {
	p := context.@allocator.alloc(64)
	context.@allocator.free(p)
	return 42
}

fn main() {
	r :: $run use_allocator()
	println(r.str())
	assert r == 42
}
