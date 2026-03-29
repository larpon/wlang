fn multiply(a int, b int) int {
  return a * b
}

fn add(a int, b int) int {
  return a + b
}

c :: $run multiply(6, 7)
d :: $run add(100, 11)

fn main() {
  println(c)
  println(d)
}
