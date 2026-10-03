fn test_array_reassign() {
	arr := []int{}
	arr = []int{}
	arr << 1
	println(arr.len)
}
