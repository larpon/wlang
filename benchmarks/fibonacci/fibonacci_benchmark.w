const iterations = 32

fn fib(n int) int {
  if n <= 1 { return n }
  return fib(n - 2) + fib(n - 1)
}

for i := 0; i < iterations; i++ {
  n := fib(i)
  println(n)
}
