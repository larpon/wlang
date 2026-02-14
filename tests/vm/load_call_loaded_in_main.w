$load './loaded.w'

fn main() {
  msg :: loaded()

  println(msg)
  assert msg == 'loaded'
}

