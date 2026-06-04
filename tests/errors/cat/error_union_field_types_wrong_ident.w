union Union {
  a f32
  b int
  c i16
}

fn main() {
  u :: U{ a: 3.14 }
  assert u.a == 3.14
}
