alias PInt = &int

fn check(p PInt) int {
  if p == nil { return 0 }
  return 1
}

fn main() {
  x := 99
  r1 := check(&x)
  r2 := check(nil)
  assert r1 == 1
  assert r2 == 0
  println(r1)
  println(r2)
}
