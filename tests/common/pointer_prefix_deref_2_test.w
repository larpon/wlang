$import mem

fn test_pointer_prefix_deref_2() {
	raw := mem.malloc(4)
	raw[0] = 0
	raw[1] = 0
	raw[2] = 0
	raw[3] = 0
	cnt := &int(raw)
	assert *cnt == 0
	*cnt = *cnt + 1
	assert *cnt == 1
	assert raw[0] == 1
	*cnt = 42
	assert *cnt == 42
	mem.free(raw)
}
