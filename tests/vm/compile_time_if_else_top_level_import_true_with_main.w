use_math :: true

$if use_math {
  $import math
} $else {
  // no math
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
  assert v == math.pi
}
