fn make_counter() {
  i := 0
  fn [i] count() int {
    i = i + 1
    println(i)
    return i
  }
  return count // error: function "make_counter" does not return anything
}

counter := make_counter()
assert counter() == 1 // "1".
assert counter() == 2 // "2".
