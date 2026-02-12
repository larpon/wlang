fn main() {
  a := 0
  for a < 100 {
    a = a + 1
    if a >= 3 {
      break
    }
    println(a)
  }
  println('done')
}
