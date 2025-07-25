fn make_counter() {
  i := 0
  fn [i] count() {
    i = i + 1
    println(i)
  }
  return count
}

counter := make_counter()
counter() // "1".
counter() // "2".

