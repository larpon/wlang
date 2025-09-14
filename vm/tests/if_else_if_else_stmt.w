a :: 42

if a < 0 {
  println('fail')
  assert false 
} else if a == 42 {
  println('ok')
  assert true
} else {
  println('fail')
  assert false 
}

if a < 10 {
  println('fail')
  assert false
} else if a < 20 {
  println('fail')
  assert false
} else {
  println('ok')
  assert true
}
