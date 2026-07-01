$import mem

// Allocate large, then shrink with realloc
ptr := mem.malloc(4096)
ptr2 := mem.realloc(ptr, 64)
mem.free(ptr2)
println(1)
assert 1 == 1
