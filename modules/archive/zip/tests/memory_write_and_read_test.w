$import mem
$import archive.zip

fn payload(n int, al mem.Allocator) []u8 {
	b := []u8{len: n, @allocator: al}
	for i in 0..n {
		b[i] = u8((i * 31) % 97)
	}
	return b
}

fn test_run() ! {
	al := mem.default_allocator()
	data := payload(9000, al)

	w := zip.new_memory_writer(u64(0), allocator: al, level: 6)!
	w.add_string('hello.txt', 'hello world')!
	w.add_dir('sub')!
	w.add_string('sub/nested.txt', 'nested', comment: 'a comment')!
	w.add_bytes('data.bin', data)!
	w.add_bytes('raw.bin', data, method: .stored)!
	w.set_comment('archive comment')!
	total :: w.finish()!
	assert w.len() == 5
	assert total == w.size()

	buf :: w.bytes()
	assert buf.len == int(total)

	assert buf[0] == u8(0x50)
	assert buf[1] == u8(0x4B)
	assert buf[2] == u8(0x03)
	assert buf[3] == u8(0x04)

	r := zip.new_bytes_reader(buf, allocator: al)!
	assert r.len() == 5
	assert r.archive_comment() == 'archive comment'
	assert !r.is_zip64()
	cd := r.central_directory()
	assert cd.end_offset == cd.offset + cd.size
	assert cd.end_offset + u64(22 + 'archive comment'.len) == total
	assert buf[int(cd.offset)] == u8(0x50) && buf[int(cd.offset) + 2] == u8(0x01) && buf[int(cd.offset) + 3] == u8(0x02)

	assert r.index_of('hello.txt') == 0
	assert r.index_of('sub/') == 1
	assert r.index_of('nope') == -1

	e0 :: r.entry(0)!
	assert e0.name == 'hello.txt'
	assert e0.uncompressed_size == u64(11)
	assert !e0.is_dir
	assert e0.is_utf8
	assert !e0.is_encrypted

	e1 :: r.entry(1)!
	assert e1.name == 'sub/'
	assert e1.is_dir
	assert e1.uncompressed_size == u64(0)

	e2 :: r.entry(2)!
	assert e2.comment == 'a comment'

	e3 :: r.entry(3)!
	assert e3.method == u16(8)
	assert e3.compressed_size < e3.uncompressed_size
	e4 :: r.entry(4)!
	assert e4.method == u16(0)
	assert e4.compressed_size == e4.uncompressed_size

	assert r.total_uncompressed() == u64(11 + 0 + 6 + 9000 + 9000)

	noise := []u8{len: 4000, @allocator: al}
	seed := u32(0xC0FFEE)
	for i in 0..4000 {
		seed = seed ^ (seed << u32(13))
		seed = seed ^ (seed >> u32(17))
		seed = seed ^ (seed << u32(5))
		noise[i] = u8(seed)
	}
	w2 := zip.new_memory_writer(u64(0), allocator: al, level: 9)!
	w2.add_bytes('noise.bin', noise)!
	w2.finish()!
	r2 := zip.new_bytes_reader(w2.bytes(), allocator: al)!
	n2 :: r2.entry(0)!
	assert n2.method == u16(0)
	assert n2.compressed_size == u64(4000)
	r2.test_all()!
	back := r2.extract_to_bytes(0)!
	assert back.len == noise.len
	for i in 0..back.len {
		assert back[i] == noise[i]
	}
	back.free()
	r2.free()
	w2.free()
	noise.free()

	got := r.extract_to_bytes(3)!
	assert got.len == data.len
	for i in 0..got.len {
		assert got[i] == data[i]
	}
	raw := r.extract_to_bytes(4)!
	assert raw.len == data.len
	for i in 0..raw.len {
		assert raw[i] == data[i]
	}
	txt := r.extract_to_bytes(0)!
	assert txt.len == 11
	assert txt[0] == u8(104)

	r.test_all()!

	if found := r.find('sub/nested.txt') {
		assert found.uncompressed_size == u64(6)
	} else {
		panic('sub/nested.txt should be in the archive')
	}

	got.free()
	raw.free()
	txt.free()
	r.free()
	w.free()
	data.free()
}
