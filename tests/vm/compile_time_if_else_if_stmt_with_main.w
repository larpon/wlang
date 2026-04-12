mode :: 2

fn get_value() int {
  $if mode == 1 {
    return 10
  } $else $if mode == 2 {
    return 20
  } $else $if mode == 3 {
    return 30
  }
  return 0
}

fn main() {
  v :: get_value()
  println(v)
  assert v == 20
}
