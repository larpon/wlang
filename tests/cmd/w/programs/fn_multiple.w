fn add(a int, b int) int {
  return a + b
}

fn square(n int) int {
  return n * n
}

fn main() {
  println(add(1, 2))
  println(square(7))
  println(add(square(3), square(4)))
}
