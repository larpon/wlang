x :: $if @os.linux {
  $if true {
    100
  }
} $else {
  fn() int { return 1 }
}

fn main() {
  println(1)
}
