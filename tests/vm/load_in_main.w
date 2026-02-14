fn main() {
  $load './loaded.w'
  msg :: loaded()

  println(msg)
  assert msg == 'loaded'
}

