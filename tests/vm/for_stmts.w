a := 0
for i := 0; i < 100; i = i + 1 {
  println(i)
  println(a)
  a = a + 1
}
for i := 0; i < 10; i = i + 1 {
  println(i)
  println(a)
  a = a + 1
}
assert a == 110
