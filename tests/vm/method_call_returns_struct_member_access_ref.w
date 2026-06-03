struct Box {
  v int
}

fn (b &Box) doubled() &Box {
  out := &Box{v: b.v * 2}
  return out
}

fn main() {
  b :: &Box{v: 5}

  assert b.doubled().v == 10

  assert b.doubled().doubled().v == 20
}
