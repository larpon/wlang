a := 0
for i := 0; i < 100; i = i + 1 {
  println(a)
  if a >= 9 {
    continue
  }
  a = a + 1
}
assert a == 9
