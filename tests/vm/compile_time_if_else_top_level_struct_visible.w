// Top-level struct declared inside `$if` branches must remain visible to the
// surrounding scope after the branch is selected.
$if @os.linux {
  struct Point {
    x int = 1
    y int = 2
  }
} $else {
  struct Point {
    x int = 10
    y int = 20
  }
}

fn main() {
  p := Point{}
  println(p.x)
  assert p.x == 1
  assert p.y == 2
}
