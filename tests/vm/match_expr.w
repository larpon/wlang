s :: 'abc'
x :: match s {
  'aaa' { 1 }
  'abc' { 2 }
  else { 3 }
}
assert x == 2

// match statement (not expression) should still work
match s {
  'abc' {
    assert true
  }
  else {
    assert false
  }
}
