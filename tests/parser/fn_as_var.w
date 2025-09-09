fn m() int {
  w := fn () int {
    return 40
  }
  return w() + 2
}
assert m() == 42
