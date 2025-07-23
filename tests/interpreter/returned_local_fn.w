fn l() {
  fn local() string {
    return 'local'
  }
  return local
}

v := l()
assert v() == 'local'

