// w:fmt off
struct Conf {
  x int
}

fn f(a int, c Conf) int {
  return a
}

fn main() {
  _ := f(1, x: 2, 3)
}
