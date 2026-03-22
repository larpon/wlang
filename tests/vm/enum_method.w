enum Color {
  red
  green
  blue
}

fn (c Color) is_warm() bool {
  return c == .red
}

c :: Color.red
assert c.is_warm()
