struct Box {
  v int
}

fn (b Box) doubled() Box {
  return Box{v: b.v * 2}
}

fn main() {
  b :: Box{v: 5}

  assert b.doubled().v == 10

  assert b.doubled().doubled().v == 20
}
