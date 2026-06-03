// Field / method access directly on a struct or union init expression.
struct Box {
  v int
}

fn (b Box) doubled() int {
  return b.v * 2
}

union Either {
  i int
  f f64
}

fn main() {
  // Direct field access on a struct init expression
  assert Box{v: 42}.v == 42
  assert (Box{v: 42}).v == 42

  // Method on a struct init expression
  assert Box{v: 5}.doubled() == 10
  assert (Box{v: 5}).doubled() == 10

  // Field access on a union init expression
  u :: Either{i: 7}
  assert u.i == 7
}
