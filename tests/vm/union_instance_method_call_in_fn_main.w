union Union {
  f1 int
}

fn (u Union) get_value() int {
  return u.f1
}

fn main() {
  u :: Union{ f1: 42 }
  result :: u.get_value()
  assert result == 42
}
