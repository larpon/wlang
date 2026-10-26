fn find_even(n int) ?int {
	if n % 2 == 0 {
		return n
	}
	return none
}

fn test_map_index_or_continue() {
	m := #{1: 10, 3: 30}
	sum := 0
	for _, k in [1, 2, 3] {
		v := m[k] or { continue }
		sum += v
	}
	assert sum == 40
}

fn test_map_index_or_block_ending_in_continue() {
	m := #{1: 10, 3: 30}
	missing := 0
	sum := 0
	for _, k in [1, 2, 3] {
		v := m[k] or {
			missing++
			continue
		}
		sum += v
	}
	assert missing == 1
	assert sum == 40
}

fn test_option_or_block_ending_in_break() {
	last := 0
	for _, n in [2, 4, 5, 6] {
		v := find_even(n) or {
			last = -1
			break
		}
		last = v
	}
	assert last == -1
}
