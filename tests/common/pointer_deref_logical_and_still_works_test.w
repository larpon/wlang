fn test_pointer_deref_logical_and_still_works() {
	a := true
	b := true
	c := a && b
	assert c == true

	d := true
	e := false
	f := d && e
	assert f == false

	x := 42
	y := &x

	assert y != nil
	assert u64(y) != 42
}
