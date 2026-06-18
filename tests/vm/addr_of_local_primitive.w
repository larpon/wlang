fn use(p &int) int {
  return *p
}

fn set(p &int, v int) {
  *p = v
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

  m := 1
  pm := &m
  *pm = 50
  assert m == 50

  n := 0
  set(&n, 77)
  assert n == 77

  k := 3
  k1 := &k
  k2 := &k
  k = 8
  assert *k1 == 8
  assert *k2 == 8
  *k1 = 9
  assert *k2 == 9
  assert k == 9
}
