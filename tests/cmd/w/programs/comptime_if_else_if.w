mode :: 2

fn main() {
  $if mode == 1 {
    println('one')
  } $else $if mode == 2 {
    println('two')
  } $else $if mode == 3 {
    println('three')
  }
}
