sum := 0
for x in 0..3 {
	for y in 0..2 {
		inner := [x, y, x * y]
		sum += inner[0] + inner[1] + inner[2]
	}
}
assert sum == 12
println(sum)
