fn main() {
	x := 42
	y := &x
	// y is a pointer (heap address), so it should not be nil and not equal to 42
	assert y != nil
	assert y != 42
}
