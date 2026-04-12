mode :: 3

$if mode == 1 {
  $println('comptime: mode is 1')
} $else $if mode == 2 {
  $println('comptime: mode is 2')
} $else {
  $println('comptime: mode is other')
}

fn main() {
  $if mode == 1 {
    println('one')
  } $else $if mode == 2 {
    println('two')
  } $else {
    println('other')
  }
}
