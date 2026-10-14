$import mem

fn test_map_init_and_read() {
	m1 := #{1: 2, 3: 4, 5: 6}
	assert m1[3] == 4
	m2 := #{1: 2 + 3, 4: 5 * 6}
	assert m2[4] == 30
	m3 := #{1: 2, 2: 3}
	assert m3[2] == 3
	m4 := #{1 + 1: 2 * 2, 3 + 3: 4 * 4}
	assert m4[6] == 16
	assert #{7: 70, 8: 80}[8] == 80
}

fn test_map_write_overwrite_len() {
	m1 := #{1: 10}
	m1[1] = 99
	assert m1[1] == 99
	m2 := #{1: 10, 2: 20}
	assert m2.len == 2
	m2[3] = 30
	assert m2[3] == 30
	assert m2.len == 3
	m3 := #[int]int{}
	assert m3.len == 0
	m4 := #{1: 10}
	assert m4[42] == 0
}

fn test_map_string_keys() {
	m1 := #{'a': 1, 'b': 2}
	assert m1['b'] == 2
	assert m1['zzz'] == 0
	m1['b'] = 22
	assert m1['b'] == 22
	k := 'o'
	assert #{'one': 1, 'two': 2}['${k}ne'] == 1
}

fn test_map_custom_allocator() {
	m1 := #[int]int{@allocator: mem.default_allocator()}
	m1[1] = 5
	assert m1[1] == 5
	ar := mem.make_arena(cap: u64(1048576))
	m2 := #[string]int{@allocator: ar.allocator()}
	m2['k'] = 9
	assert m2['k'] == 9
	ar.free()
}

fn test_map_in_and_delete() {
	m1 := #{1: 10, 2: 20}
	assert 1 in m1
	assert !(99 in m1)
	assert 99 !in m1
	assert !(1 !in m1)
	m1.delete(1)
	assert m1.len == 1
	assert !(1 in m1)
	assert 2 in m1
	m2 := #{'a': 1, 'b': 2}
	assert 'b' in m2
	assert !('z' in m2)
	m2.delete('a')
	assert !('a' in m2)
	assert m2.len == 1
	m := #{10: 100}
	a1 := #{1: 10}
	assert a1[1] in m
	assert !(a1[1] !in m)
	a2 := #{1: 99}
	assert !(a2[1] in m)
	a3 := #{'x': 'y'}
	assert a3['x'] in #{'y': 1}
}

fn test_map_nested_containers() {
	m1 := #{1: [10, 20, 30]}
	v1 := m1[1]
	assert v1[1] == 20
	m2 := #{7: [100, 200]}
	v2 := m2[7]
	assert v2[0] + v2[1] == 300
	m3 := #{1: #{2: 3}}
	inner := m3[1]
	assert inner[2] == 3
	aa := [#{1: 10}, #{2: 20}]
	m0 := aa[0]
	assert m0[1] == 10
	m5 := aa[1]
	assert m5[2] == 20
}

fn test_map_literal_right_operand_of_in() {
	assert 'y' in #{'y': 1}
	assert 'z' !in #{'y': 1}
	assert !('z' in #{'y': 1})
	assert 3 in #{1: 10, 3: 30}
	a := #{'x': 'y'}
	assert a['x'] in #{'y': 1, 'w': 2}
	found := false
	if 'w' in #{'w': true} {
		found = true
	}
	assert found
}
