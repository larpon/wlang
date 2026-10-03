$import mem

// TODO: avoid these to-be internal C calls...

a := mem.malloc(4)
a[0] = 1
a[1] = 2
a[2] = 3
a[3] = 4

b := mem.malloc(4)
b[0] = 1
b[1] = 2
b[2] = 3
b[3] = 4

assert mem.memcmp(a, b, 4) == 0

b[3] = 5
assert mem.memcmp(a, b, 4) < 0
assert mem.memcmp(b, a, 4) > 0

// only compare first 3 bytes; differing 4th byte is ignored.
assert mem.memcmp(a, b, 3) == 0

mem.free(a)
mem.free(b)
