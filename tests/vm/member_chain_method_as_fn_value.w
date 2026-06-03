struct Bumper {
  v int
}

fn (b Bumper) bump(by int) int {
  return b.v + by
}

fn main() {
  b := Bumper{v: 5}
  func := b.bump
  assert func(Bumper{v: 10}, 7) == 17
}
