use_x :: true
use_y :: true

fn add(a f64, b f64) string {
  $if use_x {
    $if use_y {
      $load '../parser/loaded.w'
      return loaded()
    }
  }
  return 'a+b' // + a + b
}

fn main() {
  c :: add(40, 2)
  println(c)
  assert c == 'loaded'
}
