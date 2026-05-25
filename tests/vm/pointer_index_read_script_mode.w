$import mem

ptr := mem.c_malloc(4)
ptr[0] = 65
ptr[1] = 66
ptr[2] = 67
ptr[3] = 68

assert ptr[0] == 65
assert ptr[1] == 66
assert ptr[2] == 67
assert ptr[3] == 68

mem.c_free(ptr)
