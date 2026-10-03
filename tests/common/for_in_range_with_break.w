sum := 0
for n in 0..10 {
	if n == 5 {
		break
	}
	sum += n
}
assert sum == 10
println(sum)
