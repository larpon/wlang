arr := [10, 20, 30]

c1 := 0
for _ in arr {
	c1 = c1 + 1
}
assert c1 == 3

c2 := 0
for _, _ in arr {
	c2 = c2 + 1
}
assert c2 == 3

s := 0
for _, x in arr {
	s += x
}
assert s == 60

is := 0
for i, _ in arr {
	is += i
}
assert is == 0 + 1 + 2

println(c1 + c2 + s + is)
