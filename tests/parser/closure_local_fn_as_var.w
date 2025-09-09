fn make_counter() fn() {
  i := 0
  count := fn [i]() int {
    i = i + 1
    println(i)
    return i
  }
  return count
}

counter := make_counter()
assert counter() == 1 // "1".
assert counter() == 2 // "2".
