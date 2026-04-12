use_math :: false

$if use_math {
  $import math
}

fn get_value() f64 {
  $if use_math {
    return math.pi
  } $else {
    return 42.0
  }
}

fn main() {
  v :: get_value()
  println(v)
  assert v == 42.0
}
