fn test_declare_local_in_for_from_outer() {
	arr := [10, 20, 30]
	for {
		x := arr[0]
		assert x == 10
		break
	}
}
