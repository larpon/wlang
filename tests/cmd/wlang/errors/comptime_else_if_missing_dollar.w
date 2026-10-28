// w:fmt off
debug :: false

fn main() {
  $if debug {
    println('a')
  } $else if !debug {
    println('b')
  }
}
