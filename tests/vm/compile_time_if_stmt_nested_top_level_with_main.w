use_x :: true
use_y :: true

$if use_x && use_y {
  $load '../parser/loaded.w'
}

fn main() {
  c := 'lol'
  $if use_x && use_y {
    c = loaded()
  }
  println(c)
  assert c == 'loaded'
}
