struct Point {
	x int
	y int
}

m := #{1: Point{x: 1, y: 2}, 2: Point{x: 3, y: 4}}
assert m.len == 2

p := m[1]
assert p.x == 1
assert p.y == 2

n := m.len
assert n == 2

sum := 0
for k, v in m {
	sum = sum + k + v.x + v.y
}
assert sum == 13

s := m.str()
assert s.len > 0
