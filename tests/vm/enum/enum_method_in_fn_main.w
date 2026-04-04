enum Color {
  red
  green
  blue
}

fn (c Color) is_warm() bool {
  return c == .red
}

fn (c Color) is_blue() bool {
  return c == Color.blue
}

fn main() {
  c :: Color.red
  assert c.is_warm()
  c2 :: Color.green
  assert !c2.is_warm()
  c3 :: Color.blue
  assert c3.is_blue()
  assert !c.is_blue()
}
