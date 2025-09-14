a := 0
for a < 100 {
  a = a + 1
  println(a)
  if a >= 9 {
    break
  }
}
assert a == 9
