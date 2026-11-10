struct MapFields {
	m      #[int]int
	nested #[string]#[int]int
}

fn make_small_map() #[int]int {
	return #{1: 10, 2: 20}
}

fn (f &MapFields) map_ref() &#[int]int {
	return &f.m
}

fn test_for_in_map_field_sees_deletes() {
	fields := MapFields{}
	for i in 0..100 {
		fields.m[i] = i
	}
	visited := 0
	for k, _ in fields.m {
		visited++
		fields.m.delete(k + 1)
	}
	assert visited == 50
	fields_ref := &fields
	visited = 0
	for k, _ in fields_ref.m {
		visited++
		fields_ref.m.delete(k + 2)
	}
	assert visited == 25
	assert fields.m.len == 25
}

fn test_for_in_map_exprs() {
	sum := 0
	for _, v in make_small_map() {
		sum += v
	}
	assert sum == 30
	fields := MapFields{}
	fields.m[1] = 1
	count := 0
	for _, _ in fields.map_ref() {
		count++
	}
	assert count == 1
	fields.nested['a'] = #{5: 50}
	fields.nested['a'][6] = 60
	sum = 0
	for _, v in fields.nested['a'] {
		sum += v
	}
	assert sum == 110
	count = 0
	for _, _ in fields.nested['none'] {
		count++
	}
	assert count == 0
}
