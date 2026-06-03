$import mem

struct Outer {
  inner Inner
}

struct Inner {
  a mem.Allocator
}

fn main() {
  o :: Outer{
    inner: Inner{a: mem.default_allocator()}
  }
  p := o.inner.a.alloc(u64(64))
  o.inner.a.free(p)
  println('ok')
}
