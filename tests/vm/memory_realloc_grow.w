$import mem

// Allocate small, then grow with realloc
ptr := mem.c_malloc(16)
ptr2 := mem.c_realloc(ptr, 1024)
ptr3 := mem.c_realloc(ptr2, 4096)
mem.c_free(ptr3)
println(1)
assert 1 == 1
