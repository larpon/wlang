struct Conf {
  x int = 1
}

fn f(c Conf) int {
  return c.x
}

fn main() {
  _ := f()
}
