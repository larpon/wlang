alias Bytes = []u8

struct Store {
	items []int
	index #[string]int
}

struct Holder {
	items &[]int = nil
}

fn push_squares(out &[]int, count int) {
	for i in 0..count {
		out << (i * i)
	}
}

fn count_words(counts &#[string]int, words []string) {
	for word in words {
		counts[word] += 1
	}
}

fn (b &Bytes) write_u8(value u8) {
	b << value
}

fn (a &[]int) push_twice(value int) {
	a << value
	a << value
}

fn (m &#[string]int) bump(key string) {
	m[key] += 1
}

fn sum(values []int) int {
	total := 0
	for value in values {
		total += value
	}
	return total
}

fn make_list(count int) &[]int {
	out := &[]int{cap: count}
	for i in 0..count {
		out << i
	}
	return out
}

fn test_ref_param_grows_local_and_field() {
	squares := []int{}
	push_squares(&squares, 4)
	assert squares == [0, 1, 4, 9]
	store := Store{}
	push_squares(&store.items, 3)
	count_words(&store.index, ['a', 'b', 'a'])
	assert store.items.len == 3
	assert store.index['a'] == 2
}

fn test_ref_alias_receiver() {
	buf :Bytes= []u8{}
	buf.write_u8(3)
	buf.write_u8(4)
	assert buf.len == 2
	assert buf[1] == 4
}

fn test_heap_header_locals_alias() {
	a := &[]int{}
	a << 1
	d := a
	for i in 0..100 {
		d << i
	}
	a << 2
	assert a.len == 102
	assert d.len == 102
	assert sum(a) == 4953
	lit := &[1, 2, 3]
	lit[1] = 20
	assert sum(lit) == 24
	m := &#[string]int{}
	m['x'] = 1
	m['x'] += 2
	assert m['x'] == 3
	assert 'x' in m
}

fn test_heap_header_returned_and_in_field() {
	h := Holder{
		items: make_list(5)
	}
	h.items << 9
	assert h.items.len == 6
	assert h.items[5] == 9
}

fn test_move() {
	local := &[]int{}
	local << 1
	local << 2
	store := Store{}
	store.items = local.move()
	local << 3
	assert store.items == [1, 2]
	assert local.len == 1
	counts := #[string]int{}
	counts['a'] = 1
	store.index = counts.move()
	counts['b'] = 2
	assert store.index.len == 1
	assert 'a' !in counts
	other := store.items.move()
	assert other.len == 2
	assert store.items.len == 0
}

fn test_ref_receivers() {
	values := []int{}
	values.push_twice(7)
	assert values == [7, 7]
	counts := #[string]int{}
	counts.bump('a')
	counts.bump('a')
	assert counts['a'] == 2
}
