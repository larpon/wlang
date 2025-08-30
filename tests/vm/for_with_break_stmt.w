a := 0
for a < 100 {
  println(a)
  a = a + 1
  if a >= 9 {
    break
  }
}
assert a == 9
