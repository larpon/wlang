struct Box {
  v int
}

fn (b Box) doubled() int {
  return b.v * 2
}

fn main() {
  b :: Box{v: 7}
  assert (b).doubled() == 14
  assert (b).v == 7
}
