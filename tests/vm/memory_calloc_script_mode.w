$import mem

buf := mem.c_calloc(4, 1)

// calloc must zero-initialize the allocated block.
assert buf[0] == 0
assert buf[1] == 0
assert buf[2] == 0
assert buf[3] == 0

mem.c_free(buf)
