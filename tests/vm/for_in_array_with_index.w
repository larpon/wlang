arr := [10, 20, 30]
s := 0
for i, x in arr {
	s += i * x
}
assert s == 0 * 10 + 1 * 20 + 2 * 30
println(s)
