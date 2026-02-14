fn wee() string {
  $load './loaded.w'
  return loaded()
}

fn main() {
  msg :: wee()

  println(msg)
  assert msg == 'loaded'
}

