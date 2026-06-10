$import mem

struct Box {}

fn (b Box) get() &void {
  return mem.c_malloc(4)
}

fn main() {
  b :: Box{}

  p :: &u8(b.get())
  p[0] = 7
  assert p[0] == 7
  mem.c_free(p)

  raw :: b.get()
  q :: &u8(raw)
  q[0] = 7
  assert q[0] == 7
  mem.c_free(raw)
}
