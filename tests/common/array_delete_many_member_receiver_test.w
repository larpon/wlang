$import mem

struct Chunk {
	code []u8
}

struct ChunkOwner {
	chunk Chunk
}

fn (h &ChunkOwner) drop_front(n int) {
	h.chunk.code.delete_many(0, n)
}

fn test_array_delete_many_member_receiver() {
	al := mem.default_allocator()
	h := ChunkOwner{
		chunk: Chunk{
			code: []u8{@allocator: al}
		}
	}
	for i := 0; i < 5; i++ {
		h.chunk.code << u8(i)
	}
	h.drop_front(2)
	println(h.chunk.code.len)
	println(h.chunk.code[0])
	h.chunk.code.free()
}
