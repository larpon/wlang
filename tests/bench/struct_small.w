struct S1 {
  f1 int = 10
  f2 int = 20
}
struct S2 {
  f1 int = 30
  f2 int = 40
  f3 int = 50
}

fn main() {
  s1 :: S1{}
  s2 :: S2{}
  println(s1.f1)
  println(s1.f2)
  println(s2.f1)
  println(s2.f3)
  assert s1.f1 == 10
  assert s1.f2 == 20
  assert s2.f1 == 30
  assert s2.f2 == 40
  assert s2.f3 == 50
}
