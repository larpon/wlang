fn test_for_increment_map_store() {
	m := #[int]int{}
	for i := 0; i < 3; m[i] = i * 10 {
		i++
	}
	assert m.len == 3
	assert m[1] == 10
	assert m[3] == 30
}

fn test_for_increment_map_store_with_continue() {
	m := #[int]int{}
	n := 0
	for i := 0; i < 4; m[i] = i * 10 {
		i++
		if i == 2 {
			continue
		}
		n++
	}
	assert m.len == 4
	assert m[2] == 20
	assert n == 3
}

fn test_for_increment_map_compound_store() {
	m := #[int]int{}
	m[0] = 0
	for j := 0; j < 3; m[0] += 1 {
		j++
	}
	assert m[0] == 3
}

fn test_for_increment_map_read_with_loop_variable() {
	r := #[int]int{}
	r[0] = 2
	r[2] = 5
	r[7] = 1
	steps := 0
	for k := 0; k < 8; k += r[k] {
		steps++
	}
	assert steps == 3
}
