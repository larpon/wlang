$import rand

fn test_module_fn_named_like_builtin_type() {
	rand.seed([u32(0), 1])
	assert rand.string(25) == 'KNffDjUSbjLVyqkNLuklqtsEq'
	assert rand.string_from_set('ab', 4).len == 4
	assert rand.uuid_v4().len == 36
	x := rand.u8()
	assert x == x
	println('ok')
}
