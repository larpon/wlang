struct Conf {
  a int
  b int
}

fn f(base int, c Conf) int {
  return base + c.a + c.b
}

fn main() {
  _ := f(1, a: 2, b: 3)
  _ := f(1, a: 2)
  _ := f(1)
}
