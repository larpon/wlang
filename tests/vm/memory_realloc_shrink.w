$import mem

// Allocate large, then shrink with realloc
ptr := mem.c_malloc(4096)
ptr2 := mem.c_realloc(ptr, 64)
mem.c_free(ptr2)
println(1)
assert 1 == 1
