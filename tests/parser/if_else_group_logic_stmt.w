w := 1
if w > 0 && (w < 0 || w < 2) {
  w = 2
} else {
  assert false
}
assert w == 2
