$import math
$import './helper' as helper
$load './values.w'

fn answer() int {
  return 42 // TODO: should be `return c_answer` but it is a bug
}

fn greeting() string {
  return 'hello' // TODO: should be `return c_greeting` but it is a bug
}

fn doubled(n int) int {
  return helper.double(n)
}

fn abs_val(x f64) f64 {
  return math.abs(x)
}
