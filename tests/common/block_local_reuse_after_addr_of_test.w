fn test_block_local_reuse_after_addr_of() {
	buf := []u8{len: 4}
	sum := 0
	for i := 0; i < 4; i++ {
		if i < 2 {
			buf[i] = u8(i + 1)
		} else {
			big :: 333
			sum = sum + big
		}
	}
	assert buf[0] == u8(1)
	assert buf[1] == u8(2)
	assert sum == 666
}
