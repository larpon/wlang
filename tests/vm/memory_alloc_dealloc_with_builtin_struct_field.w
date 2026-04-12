heap_mem :&void= nil
println('1 heap_mem:')
println(heap_mem) // nil
heap_mem = alloc(20 * 1024 * 1024)
println('2 heap_mem:')
println(heap_mem) // 0x...
dealloc(heap_mem)
heap_mem = nil
println(heap_mem) // nil

p := pop{
  gg: 43
}
p.gg = p.gg - 1
println(p.gg)
assert p.gg == 42
