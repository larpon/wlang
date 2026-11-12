fn make(n int) fn () int {
	return fn [n]() int {
		return n
	}
}

f := make(5)
f.free()
println(f())
