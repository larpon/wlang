fn test_for_empty_post_stmt() {
	text := 'abc'
	count := 0
	for i := 0; i < text.len; {
		count++
		i += 1
	}
	assert count == 3
}

fn test_for_empty_post_stmt_continue() {
	odd_sum := 0
	for i := 0; i < 6; {
		i++
		if i % 2 == 0 {
			continue
		}
		odd_sum += i
	}
	assert odd_sum == 9
}
