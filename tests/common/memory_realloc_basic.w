$import mem

ptr := mem.malloc(64)
ptr2 := mem.realloc(ptr, 128)
mem.free(ptr2)
println(42)
assert 42 == 42
