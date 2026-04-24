sum := 0
for x in [1, 2, 3] {
	for y in [10, 20] {
		for z in [100, 200] {
			inner := [x, y, z, x * y + z]
			sum += inner[0] + inner[1] + inner[2] + inner[3]
		}
	}
}
assert sum == 4164
println(sum)
