fn test_rune_infix_push() {
	digits := []rune{}
	x := 5
	y := rune(x)
	digits << (rune(x) + `0`)
	digits << (y + `1`)
	assert digits[0] == `5`
	assert digits[1] == `6`
}
