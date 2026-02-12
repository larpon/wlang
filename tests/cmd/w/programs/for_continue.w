fn main() {
  for i := 0; i < 6; i = i + 1 {
    if i == 2 || i == 4 {
      continue
    }
    println(i)
  }
}
