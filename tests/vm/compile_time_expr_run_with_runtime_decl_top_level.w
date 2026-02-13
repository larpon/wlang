fn multiply(a int, b int) int {
  return a * b
}

c :: $run multiply(6, 7)

fn main() {
  println(c)
  assert c == 42
}
