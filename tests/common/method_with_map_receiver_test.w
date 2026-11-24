fn (m #[int]int) size() int {
	return m.len
}

fn (m #[int]int) at(k int) int {
	return m[k]
}

fn (m &#[int]int) fill(n int) {
	i := 0
	for i < n {
		m[i] = i * 10
		i = i + 1
	}
}

fn (m #[int]int) sum_1_2() int {
	return m[1] + m[2]
}

fn (m #[string]int) total() int {
	return m['a'] + m['b']
}

fn test_method_with_map_receiver() {
	m := #{1: 10, 2: 20}
	assert m.size() == 2
	assert m.at(2) == 20
	assert m.sum_1_2() == 30

	m.fill(5)
	assert m.at(0) == 0
	assert m.at(4) == 40
	assert m.size() == 5

	m.delete(0)
	assert 0 !in m
	assert m.size() == 4

	s := #{'a': 5, 'b': 7}
	assert s.total() == 12
}
