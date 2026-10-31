enum Side {
	left
	right
}

fn test_array_index_by_enum() {
	fixed := [2]bool{}
	fixed[Side.right] = true
	dynamic := []int{len: 2}
	dynamic[Side.right] = 5
	assert fixed[Side.right]
	assert !fixed[Side.left]
	assert dynamic == [0, 5]
}
