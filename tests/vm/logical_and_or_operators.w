a :: 42
b :: 12
if a > 0 || b < 90 {
  println('ok')
  assert true
}

if a < 0 || b < 90 {
  println('ok')
  assert true
}

if a >= 42 && (b < 10 || b > 90) {
  println('fail')
  assert false
}

assert a > b && b < a
