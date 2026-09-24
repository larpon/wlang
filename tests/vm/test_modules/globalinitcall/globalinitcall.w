$import mem

fn double(n int) int {
	return n * 2
}

pub greeting :: 'v${double(21)}'@(mem.default_allocator())

pub answer :: double(21)
