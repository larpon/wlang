fn m() int {
  fn w() int {
    return 42
  }
  return w()
}
w() // this should error
assert m() == 42
