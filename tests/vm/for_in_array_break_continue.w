arr := [1, 2, 3, 4, 5]
sum := 0
for x in arr {
	if x == 2 {
		continue
	}
	if x == 4 {
		break
	}
	sum += x
}
assert sum == 1 + 3
println(sum)
