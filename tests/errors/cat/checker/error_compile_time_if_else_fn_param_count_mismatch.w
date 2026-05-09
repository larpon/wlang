pick :: $if @os.linux {
  fn(a int) int {
    return a
  }
} $else {
  fn() int {
    return 1
  }
}

fn main() {
  println(1)
}
