// Top-level alias declared inside `$if` branches must remain visible to the
// surrounding scope after the branch is selected.
$if @os.linux {
  alias MyInt = int
} $else {
  alias MyInt = i64
}

fn main() {
  x :: MyInt(42)
  println(x)
  assert x == 42
}
