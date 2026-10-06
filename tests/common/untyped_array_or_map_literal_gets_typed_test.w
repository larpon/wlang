struct ByteBag {
	b []u8
	m #[u8]u16
}

fn byte_count(a []u8) int {
	return a.len
}

fn byte_sum(a []u8) int {
	s := 0
	for v in a {
		s += int(v)
	}
	return s
}

fn bytes() []u8 {
	return [1, 2]
}

fn maybe_bytes() ?[]u8 {
	return [3, 4]
}

fn wide_map() #[u8]i16 {
	return #{1: -300}
}

fn test_call_argument() {
	assert byte_count([1, 200, 3]) == 3
	assert byte_sum([1, 200, 3]) == 204
}

fn test_struct_field() {
	bag := ByteBag{b: [3, 4], m: #{1: 500}}
	assert bag.b[1] == 4
	assert bag.m[1] == 500
}

fn test_declared_type() {
	x :[]u8= [5, 6]
	x << u8(7)
	assert x.len == 3
	assert x[2] == 7
	n :[][]u8: [[1, 2], [3]]
	assert n[0][1] == 2
	m :#[string][]u8: #{'a': [4, 5]}
	assert m['a'][1] == 5
	fl :[]f32: [1, 2.5]
	assert fl[1] == 2.5
}

fn test_return() {
	assert bytes()[1] == 2
	r := maybe_bytes() or { []u8{} }
	assert r[0] == 3
	assert wide_map()[1] == -300
}

fn test_push() {
	y := [][]u8{}
	y << [7, 8]
	assert y[0][1] == 8
	pm := []#[int]int{}
	pm << #{7: 70}
	assert pm[0][7] == 70
}

fn test_index_assign() {
	aa := [[u8(1)]]
	aa[0] = [2, 3]
	assert aa[0].len == 2
	assert aa[0][1] == 3
	am := [#{5: 50}]
	am[0] = #{6: 60}
	assert am[0].len == 1
	assert am[0][6] == 60
	bm := [#[u8]u8{}]
	bm[0] = #{1: 2}
	assert bm[0][1] == 2
}

fn test_assign() {
	x := []u8{}
	x = [9, 10]
	assert x[1] == 10
	mm := #{1: 2}
	mm = #{3: 4}
	assert mm.len == 1
	assert mm[3] == 4
}
