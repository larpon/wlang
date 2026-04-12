union Union {
  a i16
  b u8
  c int
}

fn main() {
  u :: Union{ a: -1234 }
  assert u.a == -1234
  assert u.b == -1234
  assert u.c == -1234
  u.c = 32000
  assert u.a == 32000
  assert u.b == 32000
}
