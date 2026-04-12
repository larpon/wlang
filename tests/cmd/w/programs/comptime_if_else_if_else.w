mode :: 5

fn main() {
  $if mode == 1 {
    println('one')
  } $else $if mode == 2 {
    println('two')
  } $else {
    println('other')
  }
}
