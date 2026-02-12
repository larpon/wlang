fn main() {
  a :: 42

  if a < 0 {
    println('negative')
  } else if a == 42 {
    println('forty-two')
  } else {
    println('other')
  }

  if a < 10 {
    println('small')
  } else if a < 20 {
    println('medium')
  } else {
    println('large')
  }
}
