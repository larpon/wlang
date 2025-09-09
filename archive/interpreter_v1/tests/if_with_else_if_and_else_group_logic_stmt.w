w := 3
check := 0
if w <= 0 {
  assert false
} else if w == 1 {
  assert false
} else if w == 2 {
  assert false
} else if w == 3 {
  assert true
  check = 1
} else {
  assert false
}
assert check == 1
println(check)

if w <= 2 {
  assert false
} else {
  assert true
  check = 2
}
assert check == 2
println(check)

if w <= 3 {
  assert true
  check = 3
}
assert check == 3
println(check)
