// w:fmt off
debug :: false

fn main() {
  $if debug {
    println('a')
  } else {
    println('b')
  }
}
