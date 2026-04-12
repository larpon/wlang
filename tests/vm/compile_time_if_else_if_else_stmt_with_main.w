mode :: 5

fn get_value() int {
  $if mode == 1 {
    return 10
  } $else $if mode == 2 {
    return 20
  } $else {
    return 99
  }
}

fn main() {
  v :: get_value()
  println(v)
  assert v == 99
}
