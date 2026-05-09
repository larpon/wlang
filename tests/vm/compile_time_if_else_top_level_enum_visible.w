// Top-level enum declared inside `$if` branches must remain visible to the
// surrounding scope after the branch is selected.
$if @os.linux {
  enum Color {
    red
    green
    blue
  }
} $else {
  enum Color {
    red
    green
  }
}

fn main() {
  c := Color.green
  println(c)
}
