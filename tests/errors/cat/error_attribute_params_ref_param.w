@[params]
struct Conf {
  x int
}

fn f(c &Conf) int {
  return c.x
}

fn main() {
  _ := f(&Conf{x: 1})
}
