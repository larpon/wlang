$import mem

fn main() {
  p := context.allocator.alloc(64)
  assert p != nil
  context.allocator.free(p)

  p2 := context.allocator.alloc(8)
  resized := context.allocator.resize(p2, 32)
  assert resized != nil
  context.allocator.free(resized)
}
