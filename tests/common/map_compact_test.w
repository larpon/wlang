fn test_map_compact_frees_deleted() {
	s := #[string]int{}
	for i in 0..1000 {
		s['k${i}'] = i
		if i >= 3 {
			s.delete('k${i - 3}')
		}
	}
	assert s.len == 3
	assert s.key_values.len == 1000
	s.compact()
	assert s.key_values.len == 3
	assert s.key_values.cap == 8
	keys := []string{}
	for k, v in s {
		keys << '${k}=${v}'
	}
	assert keys == ['k997=997', 'k998=998', 'k999=999']
	for i in 0..50 {
		s['n${i}'] = i
	}
	assert s.len == 53
	assert s['k998'] == 998
	assert s['n49'] == 49
	assert 'k10' !in s
	s.compact()
	assert s.key_values.len == 53
	empty := #[int]int{}
	empty.compact()
	assert empty.len == 0
}

fn test_map_rename_while_iterating() {
	m := #[int]int{}
	for i in 0..64 {
		m[i] = i
	}
	for i in 0..10 {
		m.delete(i)
	}
	for i in 30..64 {
		m.delete(i)
	}
	visited := 0
	for k, v in m {
		assert k in m
		visited++
		m.delete(k)
		m[k + 1000] = v
	}
	assert visited == 20
	assert m.len == 20
	assert m[1029] == 29
}

fn test_map_delete_while_iterating() {
	m := #[int]int{}
	for i in 0..100 {
		m[i] = i * 10
	}
	visited := 0
	for k, v in m {
		visited++
		assert v == k * 10
		if k % 4 != 0 {
			m.delete(k)
		}
	}
	assert m.len == 25
	assert visited == 100
	sum := 0
	for k, v in m {
		assert k % 4 == 0 && v == k * 10
		sum += k
	}
	assert sum == 1200
}

fn test_map_set_while_iterating() {
	m := #[int]int{}
	for i in 0..64 {
		m[i] = i
	}
	for i in 0..60 {
		m.delete(i)
	}
	for i in 100..160 {
		m[i] = i
	}
	visited := 0
	for k, v in m {
		visited++
		m[k] = v * 2
	}
	assert visited == 64
	assert m.len == 64
	assert m[63] == 126 && m[159] == 318
}

fn drop_odd(m &#[string]int) int {
	visited := 0
	for k, v in m {
		visited++
		if v % 2 == 1 {
			m.delete(k)
		}
	}
	return visited
}

struct ContainsMap {
	m #[string]int
}

fn test_map_param_delete_while_iterating() {
	cm := ContainsMap{}
	for i in 0..80 {
		cm.m['k${i}'] = i
	}
	assert drop_odd(&cm.m) == 80
	total := 0
	for _, v in cm.m {
		total += v
	}
	assert cm.m.len == 40
	assert total == 1560
}
