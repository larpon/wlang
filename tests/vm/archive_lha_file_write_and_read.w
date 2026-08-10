$import mem
$import os
$import archive.lha

fn payload(n int, al mem.Allocator) []u8 {
	b := []u8{len: n, @allocator: al}
	for i in 0..n {
		b[i] = u8((i * 17) % 241)
	}
	return b
}

fn run(al mem.Allocator) ! {
	base :: os.w_tmp_dir(al)
	// NOTE: the V test suite run this file from several processes at once (VM, C backend, bytecode),
	// so the directory has to be unique per process...
	dir :: 'archive_lha_file_write_and_read_${os.getpid()}'@(al)
	root :: os.join_path_single(base, dir, al)
	os.mkdir_all(root, allocator: al)!

	src_path :: os.join_path_single(root, 'payload.bin', al)
	lha_path :: os.join_path_single(root, 'test.lha', al)
	out_dir :: os.join_path_single(root, 'out', al)

	data :: payload(9000, al)
	os.write_bytes(src_path, data, al)!

	w := lha.new_file_writer(lha_path, allocator: al, level: 6)!
	w.add_string('readme.txt', 'file backed write and read')!
	w.add_dir('nested')!
	w.add_file('nested/payload.bin', src_path)!
	w.add_file('nested/copy.bin', src_path, method: .lh0)!
	total :: w.finish()!
	w.close()!
	w.free()
	assert total > u64(0)
	assert os.is_file(lha_path, al)

	r := lha.new_file_reader(lha_path, allocator: al)!
	assert r.len() == 4
	r.test_all()!

	i :: r.index_of('nested/payload.bin')
	assert i >= 0
	e :: r.entry(i)!
	assert e.uncompressed_size == u64(9000)
	assert e.compressed_size < e.uncompressed_size
	assert e.method == lha.Method.lh5

	got :: r.extract_to_bytes(i)!
	assert got.len == data.len
	for k in 0..got.len {
		assert got[k] == data[k]
	}
	got.free()

	one :: os.join_path_single(root, 'extracted.bin', al)
	n :: r.extract_to_file(i, one)!
	assert n == u64(9000)
	back :: os.read_bytes(one, al)!
	assert back.len == data.len
	for k in 0..back.len {
		assert back[k] == data[k]
	}
	back.free()

	written :: r.extract_all(out_dir)!
	assert written == 3
	assert os.is_dir(os.join_path_single(out_dir, 'nested', al), al)
	assert os.is_file(os.join_path_single(out_dir, 'readme.txt', al), al)
	assert os.is_file(os.join_path_single(out_dir, 'nested/copy.bin', al), al)

	r.free()
	data.free()

	os.rmdir_all(root, al)!
	assert !os.exists(root, al)
}

// TODO: turn into a W _test.w
fn main() {
	al := mem.default_allocator()
	run(al) or { panic(err.msg()) }
}
