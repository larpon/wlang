sum := 0
for n in 0..10 {
	if n == 5 {
		continue
	}
	sum += n
}
assert sum == 40
println(sum)
