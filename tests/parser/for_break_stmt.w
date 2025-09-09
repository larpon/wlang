it := 0
for i := 0; i < 10; i++ {
  it++
  if i == 3 {
    break
  }
}
assert it == 4
