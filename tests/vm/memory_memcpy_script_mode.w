$import mem

src := mem.c_malloc(4)
src[0] = 10
src[1] = 20
src[2] = 30
src[3] = 40

dst := mem.c_malloc(4)
mem.c_memcpy(dst, src, 4)

assert dst[0] == 10
assert dst[1] == 20
assert dst[2] == 30
assert dst[3] == 40

mem.c_free(src)
mem.c_free(dst)
