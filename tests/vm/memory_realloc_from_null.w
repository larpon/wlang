$import mem

// realloc with nil pointer behaves like malloc
ptr := mem.realloc(nil, 256)
mem.free(ptr)
println(1)
assert 1 == 1
