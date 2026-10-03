$import mem
$import archive.zip

fn run(al mem.Allocator) ! {
	data := []u8{len: 5000, @allocator: al}
	for i in 0..5000 {
		data[i] = u8(i % 251)
	}

	w := zip.new_memory_writer(u64(0), allocator: al, level: 6, zip64: .always)!
	w.add_string('a.txt', 'zip64 forced')!
	w.add_bytes('b.bin', data)!
	w.finish()!

	r := zip.new_bytes_reader(w.bytes(), allocator: al)!
	assert r.is_zip64()
	assert r.len() == 2
	r.test_all()!
	got :: r.extract_to_bytes(1)!
	assert got.len == data.len
	for i in 0..got.len {
		assert got[i] == data[i]
	}
	got.free()
	r.free()
	w.free()

	w2 := zip.new_memory_writer(u64(0), allocator: al, level: 6, zip64: .never)!
	w2.add_bytes('b.bin', data)!
	w2.finish()!
	r2 := zip.new_bytes_reader(w2.bytes(), allocator: al)!
	assert !r2.is_zip64()
	assert r2.len() == 1
	r2.test_all()!
	r2.free()
	w2.free()

	data.free()
}

fn main() {
	al := mem.default_allocator()
	run(al) or { panic(err.msg()) }
}
