fn thrice(func fn(int) int) int {
  v := 0
  for i := 1; i <= 3; i++ {
    v += func(i)
  }
  return v
}

r := thrice(fn (a int) int {
  return a + 1
})
println(r)
assert r == 9
