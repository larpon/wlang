debug :: false

fn main() {
  $if debug {
    println('debug')
  } $else {
    println('release')
  }
}
