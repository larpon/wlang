$import mem

heap_mem :&void= nil
println('initial heap_mem')
println(heap_mem) // nil
heap_mem = mem.c_malloc(20 * 1024 * 1024)
println('after malloc heap_mem')
println(heap_mem) // 0x...
println('sleep 1 seconds...')
sleep(1)
println('freeing...')
mem.c_free(heap_mem)
println(heap_mem) // ???
heap_mem = nil
println(heap_mem) // nil
