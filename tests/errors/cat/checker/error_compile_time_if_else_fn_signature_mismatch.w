pick :: $if @os.linux {
  fn() f64 {
    return 1.0
  }
} $else {
  fn() int {
    return 1
  }
}

fn main() {
  println(1)
}
