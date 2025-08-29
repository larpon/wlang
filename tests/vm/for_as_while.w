a := 42
for a <= 42 && a > 0 {
  println(a) // 42 ... 1
  a = a - 1
}
assert a == 0
