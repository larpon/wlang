x :: if true { 1 } else { 2 }
assert x == 1

y :: if false { 1 } else { 2 }
assert y == 2

z :: if false { 1 } else if true { 2 } else { 3 }
assert z == 2

// last statement value
a :: if true { w := 10; w + 5 } else { 0 }
assert a == 15

// if statement (not expression) should still work
if true {
  assert true
} else {
  assert false
}

if false {
  assert false
} else if true {
  assert true
} else {
  assert false
}
