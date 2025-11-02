a := 0
for a < 100 {
  a = a + 1
  println('a:   ' + a)
  b := 0
  for b < 10 {
    b = b + 1
    println('b: ' + b)
    if b >= 2 {
      break
    }
  }
  assert b >= 0 && b < 3
  if a >= 9 {
    break
  }
}
assert a == 9
