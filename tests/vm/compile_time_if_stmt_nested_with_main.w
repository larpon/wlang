use_math :: true
use_other :: true

$if use_math {
  $import math
}

fn add(a f64, b f64) f64 {
  $if use_math {
    $if use_other {
      return 3.0
    }
    return math.pi
  }
  return a + b
}

fn main() {
  c :: add(40, 2)
  println(c)
  assert c == 3.0
}
