enum Size {
	small = 1
	medium
	big   = 500
}

n := 9
s := Size(n)
println(s.str())
