fn fib(n int) int {
  if n <= 1 { return n }
  return fib(n - 2) + fib(n - 1)
}

for i := 0; i < 20; i++ {
  n := fib(i)
  if i == 0 {
    assert n == 0
  }
  if i == 1 || i == 2 {
    assert n == 1
  }
  if i == 9 {
    assert n == 34
  }
  if i == 19 {
    assert n == 4181
  }
  println(n)
}
// 0
// 1
// 1
// 2
// 3
// 5
// 8
// 13
// 21
// 34
// 55
// 89
// 144
// 233
// 377
// 610
// 987
// 1597
// 2584
// 4181
