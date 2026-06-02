@[params]
struct Conf {
  x int
}

alias ConfRef = &Conf

fn f(c ConfRef) int {
  return 1
}

fn main() {
}
