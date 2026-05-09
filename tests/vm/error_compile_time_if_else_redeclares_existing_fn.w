// `$if` branches must not redeclare an ident that already exists in the surrounding scope.
fn x() int {
  return 1
}

$if @os.linux {
  x :: 100
} $else {
  x :: 200
}

fn main() {
  println(x)
}
