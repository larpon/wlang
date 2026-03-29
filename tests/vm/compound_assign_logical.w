// &&= operator
x := true
x &&= true
assert x == true

y := true
y &&= false
assert y == false

z := false
z &&= true
assert z == false

// ||= operator
a := false
a ||= true
assert a == true

b := true
b ||= false
assert b == true

c := false
c ||= false
assert c == false
