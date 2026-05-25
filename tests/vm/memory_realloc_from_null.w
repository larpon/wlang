$import mem

// realloc with nil pointer behaves like malloc
ptr := mem.c_realloc(nil, 256)
mem.c_free(ptr)
println(1)
assert 1 == 1
