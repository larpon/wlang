fn abs(n int) int {
  if n < 0 {
    return 0 - n
  }
  return n
}

println(abs(5))
println(abs(-3))
println(abs(0))
