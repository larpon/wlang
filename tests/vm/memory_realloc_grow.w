$import mem

// Allocate small, then grow with realloc
ptr := mem.malloc(16)
ptr2 := mem.realloc(ptr, 1024)
ptr3 := mem.realloc(ptr2, 4096)
mem.free(ptr3)
println(1)
assert 1 == 1
