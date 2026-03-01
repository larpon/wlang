$import mem

libc :: $system_library 'libc'

fn sleep(seconds u32) u32 $foreign libc

fn alloc(size usize) &void {
	return mem.malloc(size)
}

fn dealloc(ptr &void) {
	mem.free(ptr)
}
