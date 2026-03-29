$import math
$import './helper' as helper
$load './values.w'

fn answer() int {
  return c_answer
}

fn greeting() string {
  return c_greeting
}

fn doubled(n int) int {
  return helper.double(n)
}

fn abs_val(x f64) f64 {
  return math.abs(x)
}
