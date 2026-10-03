fn test_empty_arrays_eq() {
	a1 :: []int{}
	a2 :: []int{}
	assert a1 == a2
}

fn test_arrays_eq() {
	a1 :: [1, 2, 3]
	a2 :: [1, 2, 3]
	assert a1 == a2
	assert (a1 != a2) == false
}

fn test_arrays_ne() {
	a1 :: [3, 2, 1]
	a2 :: [1, 2, 3]
	assert a1 != a2
	assert (a1 == a2) == false
}

fn test_array_literals_eq() {
	assert [1, 2, 3] == [1, 2, 3]
}
