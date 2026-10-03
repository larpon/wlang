struct OneField {
	x int
}

fn test_struct_in_array_can_be_retreived() {
	a := []OneField{}
	a << OneField{x: 7}
	assert a[0].x == 7
}
