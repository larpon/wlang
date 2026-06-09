$import mem

// TODO: avoid these to-be internal C calls...

buf := mem.c_malloc(4)
mem.c_memset(buf, 0xab, 4)

assert buf[0] == 0xab
assert buf[1] == 0xab
assert buf[2] == 0xab
assert buf[3] == 0xab

mem.c_memset(buf, 0, 4)
assert buf[0] == 0
assert buf[1] == 0
assert buf[2] == 0
assert buf[3] == 0

mem.c_free(buf)
