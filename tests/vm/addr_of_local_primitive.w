fn use(p &int) int {
  return *p
}

fn main() {
  b := 2
  p := &b
  b = 99
  assert *p == 99

  assert use(p) == 99

  a := [p]
  b = 7
  q := a[0]
  assert *q == 7

  x := 10
  y := 20
  px := &x
  py := &y
  x = 11
  y = 22
  assert *px == 11
  assert *py == 22
}
