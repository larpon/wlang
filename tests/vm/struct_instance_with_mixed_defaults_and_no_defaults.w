struct Mixed {
  f1 int = 10
  f2 int
  f3 int = 30
}

fn main() {
  m :: Mixed{f2: 20}
  println(m.f1)
  println(m.f2)
  println(m.f3)
  assert m.f1 == 10
  assert m.f2 == 20
  assert m.f3 == 30
}
