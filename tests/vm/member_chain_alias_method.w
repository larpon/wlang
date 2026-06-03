struct Inner {
  v int
}

alias MyAlias = Inner

fn (a MyAlias) bump(by int) int {
  return a.v + by
}

fn main() {
  a := MyAlias{v: 5}
  assert a.bump(7) == 12
}
