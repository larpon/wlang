fn at(f &[3]int, i int) int {
	return f[i]
}

f := [3]int{}
println(at(&f, -1))
