ii := 0
for i := 0; i < 10; i++ {
  ii++
  for j := 0; j < 10; j++ {
    ii++
    if i != 3 {
      break
    }
  }
}
assert ii == 29
