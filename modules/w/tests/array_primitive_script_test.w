a := []int{}
assert a.len == 0
assert a.cap == 0

b := []f64{}
assert b.len == 0

c := []f64{}
c << 1.0
assert c.len == 1
