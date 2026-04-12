union Union {
  a int
  b f32
  c u8
}

fn main() {
  u :: Union{ a: 42 }
  assert u.a == 42
  assert u.b == 42
  assert u.c == 42
  u.b = 99
  assert u.a == 99
  assert u.c == 99
}
