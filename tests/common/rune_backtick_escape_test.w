fn test_rune_backtick_escape() {
	x := `\``
	assert int(x) == 96
	println(int(x))
}
