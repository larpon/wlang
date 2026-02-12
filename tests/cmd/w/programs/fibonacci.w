fn fib(n int) int {
  if n < 2 { return n }
  return fib(n - 2) + fib(n - 1)
}

fn main() {
  println(fib(0))
  println(fib(1))
  println(fib(5))
  println(fib(10))
}
