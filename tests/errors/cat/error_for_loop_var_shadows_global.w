i := 100

fn count() int {
	n := 0
	for i in 0..3 {
		n += i
	}
	return n
}

println(count())
