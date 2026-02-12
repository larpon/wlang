fn add(a int, b int) int {
  return a + b
}

fn mul(a int, b int) int {
  return a * b
}

fn main() {
  println(add(mul(2, 3), mul(4, 5)))
}
