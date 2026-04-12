union Union {
  a f32
  b int
  c i16
}

fn main() {
  u :: Union{ a: 3.14 }
  assert u.a == 3.14
  assert u.b == 3.14
  assert u.c == 3.14
  u.b = 2.71
  assert u.a == 2.71
  assert u.c == 2.71
}
