fn test_for_in_key_reused_after_loop() {
	arr :: [10, 20]
	total := 0
	for i, v in arr {
		total += i * v
	}
	for i, v in arr {
		total += i + v
	}
	i :: 'text'
	assert total == 51
	assert i == 'text'
}
