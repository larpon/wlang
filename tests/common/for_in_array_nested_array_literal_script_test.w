sum := 0
for x in [10, 20, 30] {
	y := x
	inner :: [y, y * 10]
	sum += inner[0] + inner[1]
}
assert sum == 660
println(sum)
