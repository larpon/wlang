s := 'hello'
b := s.bytes()
assert b.len == 5
assert b[0] == `h`
assert b[1] == `e`
assert b[4] == `o`

b << `!`
assert b.len == 6
assert b[5] == `!`

e := ''.bytes()
assert e.len == 0
