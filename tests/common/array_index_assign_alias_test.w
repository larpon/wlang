alias Id = int

fn next_id() Id {
	return 1
}

fn test_array_index_assign_alias() {
	ids := []Id{len: 2}
	ids[0] = next_id()
	n :: 2
	ids[1] = n
	assert ids[0] + ids[1] == 3
	ids.free()
}
