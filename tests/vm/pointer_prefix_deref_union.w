union Mix {
  i int
  f f32
}

fn main() {
  u := &Mix{i: 7}
  assert u.i == 7
  assert u.f == 7

  u.i = 42
  assert u.i == 42

  u.f = 3.5
  assert u.f == 3.5

  // replace whole unioin via `*u = ...`
  *u = Mix{i: 1234}
  assert u.i == 1234
}
