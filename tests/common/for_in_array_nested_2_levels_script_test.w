sum := 0
for x in [1, 2, 3] {
	for y in [10, 20] {
		inner :: [x, y, x * y]
		sum += inner[0] + inner[1] + inner[2]
	}
}
assert sum == 282
println(sum)
