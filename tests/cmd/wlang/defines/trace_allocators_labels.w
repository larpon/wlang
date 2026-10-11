// Run with `-d trace_allocators` (see `cmd_wlang_defines_test.v`).
// TODO: run as a `_test.w` with `$test { w_flags: ... }`?
$import mem

fn pool_proc(ud &void, mode mem.AllocatorMode, size u64, ptr &void) &void {
	if mode == mem.AllocatorMode.alloc {
		return mem.malloc(usize(size))
	}
	if mode == mem.AllocatorMode.resize {
		return mem.realloc(ptr, usize(size))
	}
	mem.free(ptr)
	return nil
}

fn main() {
	// 'default'
	d :: mem.default_allocator()
	p :: d.alloc(8)
	d.free(p)

	// 'pool'
	pool :: mem.Allocator{
		label:     'pool'
		on_alloc:  pool_proc
		user_data: nil
	}

	arr := []int{len: 3, @allocator: pool}
	arr[0] = 1

	push_context {
		context.@allocator = pool
		s :: 'hello world'.substr(0, 5)
	}
}
