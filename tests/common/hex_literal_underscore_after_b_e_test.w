fn test_hex_literal_underscore_after_b_e() {
	assert u64(0x0423efab_3ce9124b) == u64(0x0423efab3ce9124b)
	assert u64(0x0141c0ce_17ff72ad) == u64(0x0141c0ce17ff72ad)
	assert 0x12_34 == 0x1234
}
