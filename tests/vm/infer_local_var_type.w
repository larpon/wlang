$import mem

fn probe() bool {
  a := context.allocator
  return a.on_alloc == nil
}

fn main() {
  assert probe() == false
}
