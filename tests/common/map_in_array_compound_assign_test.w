fn test_map_in_array_compound_assign() {
	digits := []#[int]int{len: 2}
	digits[0][1] = 3
	digits[0][1] += 2
	digits[0][1]++
	assert digits[0][1] == 6
	println(digits[0])
}
