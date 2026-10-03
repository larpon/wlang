$import mem

$test {
	compare: false // prints memory addresses
}

fn test_memory_malloc_and_free_in_main() {
	heap_mem :&void= nil
	println('1 heap_mem:')
	println(heap_mem) // nil
	heap_mem = mem.malloc(20 * 1024 * 1024)
	println('2 heap_mem:')
	println(heap_mem) // 0x...
	mem.free(heap_mem)
	heap_mem = nil
	println(heap_mem) // nil
}
