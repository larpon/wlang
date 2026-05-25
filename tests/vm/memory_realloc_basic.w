$import mem

ptr := mem.c_malloc(64)
ptr2 := mem.c_realloc(ptr, 128)
mem.c_free(ptr2)
println(42)
assert 42 == 42
