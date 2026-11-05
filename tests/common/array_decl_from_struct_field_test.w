struct ArrAndMapFields {
	arr []int
	m   #[string]int
}

fn test_array_decl_from_struct_field() {
	h := ArrAndMapFields{arr: []int{cap: 4}, m: #[string]int{}}
	h.arr << 1
	h.arr << 2

	a := h.arr
	a << 3
	assert a.len == 3
	assert h.arr.len == 2

	a[0] = 42
	assert h.arr[0] == 42

	b :: h.arr
	h.arr = []int{cap: 1}
	assert b.len == 2
	assert h.arr.len == 0

	h.m['k'] = 7
	mm :: h.m
	h.m = #[string]int{}
	assert mm.len == 1
	assert h.m.len == 0

	// NOTE: no frees
}
