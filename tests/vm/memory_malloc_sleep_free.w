heap_mem :&void= nil
println('initial heap_mem')
println(heap_mem) // nil
heap_mem = builtin.malloc(1024 * 1024 * 1024 * 1024 * 1024)
println('after malloc heap_mem')
println(heap_mem) // 0x...
println('sleep 2 seconds...')
builtin.sleep(2)
println('freeing...')
builtin.free(heap_mem)
println(heap_mem) // ???
heap_mem = nil
println(heap_mem) // nil
