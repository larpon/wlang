it := 0
for i := 0; i < 10; i++ {
  if it > 0 {
    continue
  }
  it++
  println(it)
}
println(it)
assert it == 1
