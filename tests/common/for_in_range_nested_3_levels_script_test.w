sum := 0
for x in 0..3 {
	for y in 0..2 {
		for z in 0..2 {
			inner :: [x, y, z, x * y * z]
			sum += inner[0] + inner[1] + inner[2] + inner[3]
		}
	}
}
assert sum == 27
println(sum)
