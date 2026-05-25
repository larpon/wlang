$import mem

ptr := mem.c_malloc(4)
ptr[0] = 10
ptr[1] = 20
ptr[2] = 30
ptr[3] = 40

assert ptr[0] == 10
assert ptr[1] == 20
assert ptr[2] == 30
assert ptr[3] == 40

ptr[2] = 99
assert ptr[2] == 99
assert ptr[1] == 20  // unchanged

mem.c_free(ptr)
