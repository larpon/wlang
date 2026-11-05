struct Rec {
	n int
}

union Num {
	i int
	f f32
}

fn test_map_ref_struct_value_str() {
	m := #[string]&Rec{}
	r := &Rec{n: 1}
	m['k'] = r
	assert '${m}'@temp == "#{'k': &Rec {\n  n: 1\n}}"
	m.free()
	context.@allocator.free(r)
}

fn test_map_ref_union_value_str() {
	m := #[string]&Num{}
	u := &Num{i: 2}
	m['u'] = u
	assert '${m}'@temp == "#{'u': &Num{...}}"
	m.free()
	context.@allocator.free(u)
}

fn test_map_ref_primitive_value_str_like_array_elem() {
	i := 5
	m := #[string]&int{}
	m['i'] = &i
	a := []&int{}
	a << &i
	astr := '${a}'@temp
	addr :: astr.substr(1, int(astr.len) - 1, context.temp_allocator)
	assert '${m}'@temp == "#{'i': ${addr}}"@temp
	m.free()
	a.free()
}
