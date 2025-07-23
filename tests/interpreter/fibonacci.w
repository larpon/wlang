fn fib(n int) int {
  if n <= 1 { return n }
  return fib(n - 2) + fib(n - 1)
}

for i := 0; i < 20; i = i + 1 {
  println(fib(i))
}
