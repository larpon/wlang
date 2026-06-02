@[params]
struct Conf {
  x int
}

fn f(a int, c Conf) int {
  return a + c.x
}

fn main() {
  _ := f(x: 5)
}
