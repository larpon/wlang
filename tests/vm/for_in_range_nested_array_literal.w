sum := 0
for x in 0..3 {
	inner := [x, x * 10]
	sum += inner[0] + inner[1]
}
assert sum == 33
println(sum)
