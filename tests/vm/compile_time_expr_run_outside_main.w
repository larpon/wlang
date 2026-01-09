fn add(a int, b int) int {
  return a + b
}

c :: $run add(40, 2)

fn main() {
  println(c)
  assert c == 42
}
