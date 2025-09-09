a :: 42

if a < 0 {
  println('fail')
  assert false 
}
assert true
println('ok')
if a > 0 {
  assert true
  println('ok')
} else {
  println('fail')
  assert false
}
