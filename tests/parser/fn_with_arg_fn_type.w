fn thrice(func fn (int) void) {
	for i := 1; i <= 3; i++ {
		func(i)
	}
}

thrice(fn(a int) {
	println(a)
})
