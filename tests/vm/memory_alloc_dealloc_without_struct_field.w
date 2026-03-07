heap_mem :&void= nil
println('1 heap_mem:')
println(heap_mem) // nil
heap_mem = alloc(20 * 1024 * 1024)
println('2 heap_mem:')
println(heap_mem) // 0x...
dealloc(heap_mem)
heap_mem = nil
println(heap_mem) // nil

// TODO: this is a `builtin` type, and it's fields does not get initialized in the vm.Compiler as they
// should. Writing "p := Pop{gg: 2}" works, but without the explicit field it does not must be related to
// registring of StructDeclStmt or StructInitExpr for `builtin` (Cat.include_builtin) vs. the ones that work
// in normal W code. It is odd since tests/vm/memory_alloc_dealloc_with_builtin_struct_field.w works
p := Pop{}
p.gg = p.gg - 1
println(p.gg)
