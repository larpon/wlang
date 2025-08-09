fn make_counter() { // TODO: fn() int {
  i := 0
  fn [i] count() int {
    i = i + 1
    println(i)
    return i
  }
  return count
}

counter := make_counter()
assert counter() == 1 // "1".
assert counter() == 2 // "2".
