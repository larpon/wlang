pick :: $if @os.linux {
  fn pick() int {
    return 1
  }
} $else {
  fn pick() int {
    return 2
  }
}

fn main() {
  println(pick())
}
