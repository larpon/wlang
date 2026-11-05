$import mem

c_block_size :: 65536

c_blocks_over_2gib :: 32769

struct Block64K {
	bytes [c_block_size]u8
}

fn test_push_and_pop_past_2gib() {
	data := mem.malloc(usize(c_blocks_over_2gib + 1) * usize(c_block_size))
	assert data != nil
	blocks := []Block64K{}
	blocks.data = data
	blocks.cap = c_blocks_over_2gib + 1
	blocks.len = c_blocks_over_2gib
	block := Block64K{}
	block.bytes[7] = 42
	blocks << block
	last :: &u8(data + isize(c_blocks_over_2gib) * isize(c_block_size))
	assert last[7] == 42
	assert blocks[c_blocks_over_2gib].bytes[7] == 42
	popped :: blocks.pop()
	assert popped.bytes[7] == 42
	mem.free(data)
}
