fn m() int {
  fn w() int {
    return 40
  }
  return w() + 2
}
assert m() == 42
